import Foundation
import IOKit
import IOKit.hid

public struct HIDMatch: Hashable, Sendable {
    public let vendorID: Int
    public let productID: Int
    public init(vendorID: Int, productID: Int) {
        self.vendorID = vendorID
        self.productID = productID
    }
    public var description: String {
        String(format: "%04x:%04x", vendorID, productID)
    }
}

public struct HIDDeviceInfo: Sendable {
    public let vendorID: Int
    public let productID: Int
    public let product: String
    public let manufacturer: String
    public let serialNumber: String
    public let locationID: Int
    public var match: HIDMatch { HIDMatch(vendorID: vendorID, productID: productID) }
}

public enum HIDError: Error, LocalizedError {
    case managerOpenFailed(IOReturn)
    case busy
    case ambiguous
    case notFound
    case openFailed(IOReturn)
    case writeFailed(IOReturn)
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .managerOpenFailed(let r):
            return "Could not open the HID manager (IOReturn 0x\(String(format: "%08x", r)))."
        case .busy: return "The flash is in use. Wait for any update to finish, close other updaters, then rescan USB."
        case .ambiguous: return "Connect only one Godox device and try again."
        case .notFound:
            return "No matching device is connected."
        case .openFailed(let r):
            return "Could not open the device (IOReturn 0x\(String(format: "%08x", r)))."
        case .writeFailed(let r):
            return "Could not write to the device (IOReturn 0x\(String(format: "%08x", r)))."
        case .timedOut:
            return "The device did not respond in time."
        }
    }
}

/// Serialize Bolt and boltctl sessions even if the HID driver permits another open.
/// The kernel releases this lock on process exit, including a crash.
final class UpdaterLease {
    private let fd: Int32

    init(directory: URL = DeviceHistory.storeURL.deletingLastPathComponent()) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fd = Darwin.open(directory.appendingPathComponent("updater.lock").path,
                         O_RDWR | O_CREAT | O_EXLOCK | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            if errno == EWOULDBLOCK { throw HIDError.busy }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    deinit { Darwin.close(fd) }
}

/// A connected Godox device, driven over raw USB HID.
///
/// Reports arrive on a private run-loop thread and are queued; `read(timeout:)`
/// pops from that queue, which keeps the update state machine easy to follow.
public final class HIDDevice: @unchecked Sendable {
    public let info: HIDDeviceInfo

    // The pump owns its callback state, never the public handle. Dropping the
    // last handle therefore still runs deinit and synchronously stops the pump.
    private final class Reader: @unchecked Sendable {
        let device: IOHIDDevice
        let manager: IOHIDManager
        let lock = NSCondition()
        var queue: [Frame] = []
        var lease: UpdaterLease?
        var runLoop: CFRunLoop?

        init(device: IOHIDDevice, manager: IOHIDManager, lease: UpdaterLease) {
            self.device = device
            self.manager = manager
            self.lease = lease
        }

        func enqueue(_ frame: Frame) {
            lock.lock()
            queue.append(frame)
            lock.signal()
            lock.unlock()
        }
    }

    private let reader: Reader
    private var thread: Thread?
    private var closed = false

    /// The stock updater sends the *identify* command twice, but every update
    /// frame exactly once — confirmed by capturing a real update. Duplicating
    /// update frames would corrupt the image, so this defaults to off and is
    /// opted into per write.
    public var duplicateWrites = false

    private init(device: IOHIDDevice, manager: IOHIDManager, info: HIDDeviceInfo, lease: UpdaterLease) {
        reader = Reader(device: device, manager: manager, lease: lease)
        self.info = info
    }

    // MARK: - Discovery

    private static func makeManager(_ matches: [HIDMatch]) -> IOHIDManager {
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDManagerOptions.independentDevices.rawValue)
        let criteria = matches.map {
            [kIOHIDVendorIDKey: $0.vendorID, kIOHIDProductIDKey: $0.productID] as CFDictionary
        }
        IOHIDManagerSetDeviceMatchingMultiple(mgr, criteria as CFArray)
        return mgr
    }

    private static func readInfo(_ dev: IOHIDDevice) -> HIDDeviceInfo {
        func int(_ key: String) -> Int {
            (IOHIDDeviceGetProperty(dev, key as CFString) as? Int) ?? 0
        }
        func str(_ key: String) -> String {
            (IOHIDDeviceGetProperty(dev, key as CFString) as? String) ?? ""
        }
        return HIDDeviceInfo(
            vendorID: int(kIOHIDVendorIDKey),
            productID: int(kIOHIDProductIDKey),
            product: str(kIOHIDProductKey),
            manufacturer: str(kIOHIDManufacturerKey),
            serialNumber: str(kIOHIDSerialNumberKey),
            locationID: int(kIOHIDLocationIDKey)
        )
    }

    /// Lists every currently attached device matching any of `matches`.
    public static func discover(matching matches: [HIDMatch]) throws -> [HIDDeviceInfo] {
        let mgr = makeManager(matches)
        let r = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else { throw HIDError.managerOpenFailed(r) }
        defer { IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone)) }
        let set = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> ?? []
        return set.map(readInfo).filter { $0.product == "Godox_IAP" }.sorted { $0.locationID < $1.locationID }
    }

    /// Require an unambiguous target even if devices changed after discovery.
    public static func open(matching matches: [HIDMatch]) throws -> HIDDevice {
        let lease = try UpdaterLease()
        let mgr = makeManager(matches)
        let r = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else { throw HIDError.managerOpenFailed(r) }
        let devices = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> ?? []).filter { readInfo($0).product == "Godox_IAP" }
        guard devices.count == 1, let dev = devices.first else {
            IOHIDManagerClose(mgr, 0)
            throw devices.isEmpty ? HIDError.notFound : HIDError.ambiguous
        }
        let info = readInfo(dev)
        // Discovery never opens the devices. Only seize the single validated updater.
        let result = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        guard result == kIOReturnSuccess else {
            IOHIDManagerClose(mgr, 0)
            if result == kIOReturnExclusiveAccess || result == kIOReturnBusy { throw HIDError.busy }
            throw HIDError.openFailed(result)
        }

        let handle = HIDDevice(device: dev, manager: mgr, info: info, lease: lease)
        handle.startReading()
        return handle
    }

    // MARK: - Input pump

    private func startReading() {
        let ready = DispatchSemaphore(value: 0)
        let t = Thread { [reader] in
            reader.lock.lock()
            reader.runLoop = CFRunLoopGetCurrent()
            reader.lock.unlock()

            let ctx = Unmanaged.passUnretained(reader).toOpaque()
            // Keep HID's borrowed buffer alive until the device is unscheduled.
            var input = [UInt8](repeating: 0, count: Frame.size)
            input.withUnsafeMutableBufferPointer { buf in
                IOHIDDeviceRegisterInputReportCallback(
                    reader.device, buf.baseAddress!, buf.count,
                    { context, result, _, _, reportID, report, length in
                        guard let context, result == kIOReturnSuccess, reportID == 0,
                              length == Frame.size else { return }
                        let me = Unmanaged<Reader>.fromOpaque(context).takeUnretainedValue()
                        me.enqueue(Frame(raw: Array(UnsafeBufferPointer(start: report, count: length))))
                    }, ctx)
                let loop = CFRunLoopGetCurrent()!
                IOHIDDeviceScheduleWithRunLoop(reader.device, loop, CFRunLoopMode.defaultMode.rawValue)
                ready.signal()
                while !Thread.current.isCancelled {
                    CFRunLoopRunInMode(.defaultMode, 0.25, true)
                }
                IOHIDDeviceUnscheduleFromRunLoop(reader.device, loop, CFRunLoopMode.defaultMode.rawValue)
                IOHIDDeviceClose(reader.device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
                IOHIDManagerClose(reader.manager, 0)
                reader.lock.lock()
                reader.runLoop = nil
                reader.lease = nil
                reader.lock.broadcast()
                reader.lock.unlock()
            }
        }
        t.name = "GodoxKit.HIDDevice"
        t.qualityOfService = .userInitiated
        thread = t
        t.start()
        ready.wait()
    }

    // MARK: - I/O

    /// Sends one frame, optionally twice (only the identify command is
    /// duplicated by the stock tool).
    public func write(_ frame: Frame, duplicate: Bool? = nil) throws {
        let twice = duplicate ?? duplicateWrites
        let bytes = frame.bytes
        for _ in 0..<(twice ? 2 : 1) {
            // Report ID 0 — this descriptor declares no report IDs.
            let r = IOHIDDeviceSetReport(reader.device, kIOHIDReportTypeOutput, 0, bytes, bytes.count)
            guard r == kIOReturnSuccess else { throw HIDError.writeFailed(r) }
        }
    }

    /// Sends a bulk data frame exactly once — duplicating these would corrupt the image.
    public func writeBulk(_ frame: Frame) throws {
        try write(frame, duplicate: false)
    }

    /// Pops the next received frame, waiting up to `timeout` seconds.
    public func read(timeout: TimeInterval) throws -> Frame {
        let deadline = Date().addingTimeInterval(timeout)
        let lock = reader.lock
        lock.lock()
        defer { lock.unlock() }
        while reader.queue.isEmpty {
            if closed { throw HIDError.notFound }
            if !lock.wait(until: deadline) { throw HIDError.timedOut }
        }
        return reader.queue.removeFirst()
    }

    /// Waits for the next frame carrying `command`, discarding others.
    public func read(command: Command, timeout: TimeInterval) throws -> Frame {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { throw HIDError.timedOut }
            let f = try read(timeout: remaining)
            if f.hasCommandHeader && f.rawCommand == command.rawValue { return f }
        }
    }

    public func drain() {
        let lock = reader.lock
        lock.lock(); reader.queue.removeAll(); lock.unlock()
    }

    public func close() {
        let lock = reader.lock
        lock.lock(); defer { lock.unlock() }
        if !closed {
            closed = true
            thread?.cancel()
            if let rl = reader.runLoop { CFRunLoopStop(rl) }
        }
        // Rescan may reopen immediately. Wait until both the HID seize and file lock are gone.
        guard Thread.current !== thread else { return }
        while reader.lease != nil { lock.wait() }
    }

    deinit { close() }
}
