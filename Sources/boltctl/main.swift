import Foundation
import GodoxKit

let usage = """
boltctl — Godox firmware tooling, native on Apple silicon and Intel

USAGE
  boltctl detect                 List connected Godox devices
  boltctl identify [--raw]       Ask the connected device what it is
                                 (--raw dumps the full reply frame)
  boltctl inspect <file.bin>     Parse and validate a Godox firmware file
  boltctl plan <file.bin>        Show the exact frame sequence an update would send
  boltctl catalog [device]       Fetch Godox's live firmware index
  boltctl generations            Show update generations and their coverage
  boltctl flash <file.bin> --write [--accept-version-risk]
                                 Consent for unknown versions, downgrades or untested files
  boltctl history                Devices Bolt has seen, and what it last wrote
  boltctl sweep [--quiet]        Check Godox for firmware newer than the version
                                 confirmed for each known device
  boltctl archive                List firmware in the local archive
  boltctl fingerprint <dump.bin> Identify which version a SWD flash dump contains
  boltctl changelog <device> [--since Vx.y]
                                 Version history from the archived instructions PDF
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("error: " + message + "\n").utf8))
    exit(1)
}

func describe(_ i: FirmwareFile.Integrity) -> String {
    switch i {
    case .verified:         return "embedded MD5 verified"
    case .noEmbeddedDigest: return "no embedded MD5 (not all containers carry one)"
    case .mismatch(let e, let a): return "MD5 MISMATCH — expected \(e), got \(a). Do not flash."
    }
}

func openDevice() throws -> (HIDDevice, Generation) {
    let found = try HIDDevice.discover(matching: Generations.allMatches)
    guard let first = found.first,
          let gen = Generations.generation(for: first.match) else {
        fail("no Godox device connected. Plug one in over USB and put it in update mode.")
    }
    guard found.count == 1 else { fail("Connect only one Godox device.") }
    return (try HIDDevice.open(matching: [first.match]), gen)
}

let args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { print(usage); exit(0) }

do {
switch command {
case "--help", "-h", "help": print(usage)

case "detect":
    let found = try HIDDevice.discover(matching: Generations.allMatches)
    if found.isEmpty {
        print("No Godox device connected.")
        exit(0)
    }
    for d in found {
        let gen = Generations.generation(for: d.match)?.name ?? "unknown"
        print("""
        \(d.product)
          USB          \(String(format: "%04x:%04x", d.vendorID, d.productID))
          manufacturer \(d.manufacturer)
          serial       \(d.serialNumber)
          generation   \(gen)
        """)
    }

case "identify":
    let (dev, gen) = try openDevice()
    defer { dev.close() }

    if args.contains("--raw") {
        // Same 0xA0 the stock tool sends — dump everything that comes back,
        // to see whether any payload byte beyond the model string is used.
        dev.drain()
        try dev.write(Frame(command: .readDeviceID), duplicate: true)
        let reply = try dev.read(command: .deviceIDReply, timeout: 2.0)
        let payload = Array(reply.payload)
        let used = payload.lastIndex { $0 != 0 }.map { $0 + 1 } ?? 0
        print("""
        reply frame (64 bytes)
        \(reply.hexDump)

        header       \(String(format: "%02x %02x", reply.bytes[0], reply.bytes[1]))
        command      0x\(String(format: "%02x", reply.rawCommand))
        checksum     \(reply.isChecksumValid ? "valid" : "INVALID")
        payload      \(payload.count) bytes, \(used) non-zero
        as text      "\(reply.payloadString)"
        """)
        if used > reply.payloadString.utf8.count {
            print("\n  NOTE: payload carries \(used) meaningful bytes but the model "
                  + "string is only \(reply.payloadString.utf8.count) — extra data present.")
        }
        exit(0)
    }

    let id = try gen.identify(dev)
    DeviceHistory.recordSeen(id)
    print("""
    Device       \(id.deviceID)
    Generation   \(gen.name)
    USB product  \(id.info.product)
    Serial       \(id.info.serialNumber)
    Protocol     \(id.speaksModernProtocol ? "modern (V2.0)" : "legacy")
    """)

case "inspect":
    guard args.count > 1 else { fail("usage: boltctl inspect <file.bin>") }
    let fw = try FirmwareFile(contentsOf: URL(fileURLWithPath: args[1]))
    print("""
    Name         \(fw.name)
    Device(s)    \(fw.deviceID)
    Version      \(fw.version)
    Payload      \(fw.byteCount) bytes (\(String(format: "%.1f", Double(fw.byteCount) / 1024)) KB)
    Blocks       \(fw.blockCount) x 1 KB
    Trailer      recognized
    Integrity    \(describe(fw.integrity))
    """)

case "frames":
    // Raw hex of the first N frames, for diffing against a capture of the
    // stock updater.
    guard args.count > 1 else { fail("usage: boltctl frames <file.bin> [count]") }
    let fwF = try FirmwareFile(contentsOf: URL(fileURLWithPath: args[1]))
    let countF = max(0, args.count > 2 ? (Int(args[2]) ?? 24) : 24)
    for f in G3().plan(for: fwF).prefix(countF) {
        print(f.bytes.map { String(format: "%02x", $0) }.joined(separator: " "))
    }

case "plan":
    guard args.count > 1 else { fail("usage: boltctl plan <file.bin>") }
    let fw = try FirmwareFile(contentsOf: URL(fileURLWithPath: args[1]))
    let frames = G3().plan(for: fw)
    let dataFrames = frames.filter { !$0.hasCommandHeader }.count
    print("""
    Firmware     \(fw.name)
    Total frames \(frames.count)
      commands   \(frames.count - dataFrames)
      bulk data  \(dataFrames)
    Transfer     \(frames.count * 64) bytes over the wire

    First frames:
    """)
    for (i, f) in frames.prefix(3).enumerated() {
        let kind = f.hasCommandHeader
            ? "command 0x\(String(format: "%02x", f.rawCommand))" : "bulk data"
        print("  [\(i)] \(kind)")
        print(f.hexDump.split(separator: "\n").map { "        " + $0 }.joined(separator: "\n"))
    }

case "catalog":
    let catalog = try await Catalog.fetch()
    let filter = args.count > 1 ? args[1] : nil
    let shown = filter.map { f in
        catalog.entries.filter { $0.deviceID.localizedCaseInsensitiveContains(f) }
    } ?? catalog.entries
    print("Godox firmware index — \(catalog.entries.count) devices"
          + " (language: \(CatalogLanguage.system == .chinese ? "中文" : "English"))\n")
    for e in shown.sorted(by: { $0.deviceID < $1.deviceID }) {
        print("\(e.deviceID.padding(toLength: 22, withPad: " ", startingAt: 0)) \(e.version)   \(e.releaseDate)")
        if filter != nil, !e.updateNotes.isEmpty {
            print("    \(e.updateNotes)")
            print("    \(catalog.downloadURL(for: e).absoluteString)")
        }
    }

case "flash":
    let paths = args.dropFirst().filter { $0 != "--write" && $0 != "--accept-version-risk" }
    guard paths.count == 1, let filePath = paths.first, !filePath.hasPrefix("--") else {
        fail("usage: boltctl flash <file.bin> --write [--accept-version-risk]")
    }
    guard args.contains("--write") else {
        fail("""
        refusing to write without --write.

          This writes firmware to the connected device. An interruption
          can leave the unit unusable. Recovery is not guaranteed.
          Re-run with --write once you are sure.
        """)
    }
    let fwFlash = try FirmwareFile(contentsOf: URL(fileURLWithPath: filePath))
    let (devF, genF) = try openDevice()
    defer { devF.close() }
    let idF = try genF.identify(devF)
    try fwFlash.validateForWrite(to: idF.deviceID)
    guard fwFlash.matches(deviceID: idF.deviceID) else {
        fail("this firmware is for \(fwFlash.deviceID), but the connected unit is \(idF.deviceID).")
    }
    let record = DeviceHistory.recordSeen(idF)
    let untested = idF.deviceID == "iT32" && fwFlash.version != "V1.17"
    if untested { print("Untested firmware. Only V1.17 has been tested on iT32 hardware.") }
    let risk = record.knownVersion.map { !$0.isParsable || FirmwareVersion(fwFlash.version) < $0 } ?? true
    if (risk || untested) && !args.contains("--accept-version-risk") {
        let baseline = record.transferUnfinished == true ? "interrupted transfer" :
            record.restartFailed == true ? "restart failed" : (record.confirmedVersion ?? "unknown")
        fail("Last confirmation: \(baseline) → \(fwFlash.version) on \(idF.deviceID). Possible downgrade or untested firmware. Check Device Info and add --accept-version-risk to proceed.")
    }
    guard DeviceHistory.confirm(id: record.id, version: nil, startingTransfer: true) != nil else {
        fail("Could not save device history. Nothing was written.")
    }
    let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Writing firmware")
    defer { ProcessInfo.processInfo.endActivity(activity) }
    print("Writing \(fwFlash.name) to \(idF.deviceID) — do not unplug.")
    var lastPct = -1
    try genF.update(devF, identity: idF, firmware: fwFlash) { p in
        if case .writing(let b, let of) = p.phase {
            let pct = b * 100 / of
            if pct != lastPct {
                lastPct = pct
                FileHandle.standardError.write(Data("\r  \(pct)%  block \(b)/\(of)".utf8))
            }
        }
    }
    DeviceHistory.recordFlash(idF, firmware: fwFlash)
    print("\nTransfer complete. Check \(fwFlash.version) in Device Info after restarting the flash.")

case "history":
    let records = DeviceHistory.load()
    if records.isEmpty {
        print("No devices recorded yet. Connect one and run `boltctl identify`.")
        exit(0)
    }
    let stamp = DateFormatter()
    stamp.dateStyle = .medium; stamp.timeStyle = .short
    print("Known devices (\(DeviceHistory.storeURL.path))\n")
    for r in records.sorted(by: { $0.deviceID < $1.deviceID }) {
        let flashed = r.lastFlashedVersion.map { v in
            "\(v) on \(r.lastFlashedAt.map(stamp.string(from:)) ?? "?")"
        } ?? "never flashed by Bolt"
        print("\(r.deviceID.padding(toLength: 20, withPad: " ", startingAt: 0)) serial \(r.serialNumber)")
        print("  confirmed       \(r.confirmedVersion ?? "unknown")")
        if r.restartFailed == true { print("  restart failed") }
        if r.transferUnfinished == true { print("  transfer interrupted") }
        print("  last written    \(flashed)")
        print("  last seen       \(stamp.string(from: r.lastSeen))")
    }

case "sweep":
    let quiet = args.contains("--quiet")
    let results = try await Sweep.run()
    if results.isEmpty {
        if !quiet { print("No devices recorded yet — nothing to sweep.") }
        exit(0)
    }
    let updates = results.filter { $0.status == .updateAvailable }

    if quiet {
        // Only speak up when there is something to act on, so a scheduled run
        // stays silent until it matters.
        for u in updates {
            print("\(u.record.deviceID): \(u.record.confirmedVersion ?? "?") -> \(u.latestVersion ?? "?")")
        }
        exit(0)
    }

    print("Swept \(results.count) device(s) against Godox's index\n")
    for r in results {
        let name = r.record.deviceID.padding(toLength: 20, withPad: " ", startingAt: 0)
        switch r.status {
        case .updateAvailable:
            print("\(name) UPDATE  \(r.record.confirmedVersion ?? "?") -> \(r.latestVersion ?? "?")")
            if let notes = r.entry?.updateNotes, !notes.isEmpty { print("                     \(notes)") }
            if let url = r.downloadURL { print("                     \(url.absoluteString)") }
        case .upToDate:
            print("\(name) ok      \(r.latestVersion ?? "?")")
        case .unknownBaseline:
            print("\(name) ?       latest \(r.latestVersion ?? "?") — installed version unconfirmed")
        case .notInCatalog:
            print("\(name) —       not listed by Godox")
        }
    }
    if !updates.isEmpty {
        print("\n\(updates.count) update(s) available.")
    }

case "archive":
    let archive = FirmwareArchive()
    let entries = archive.entries()
    if entries.isEmpty {
        print("Archive is empty (\(archive.directory.path)).")
        print("Downloaded firmware is cached here automatically.")
        exit(0)
    }
    print("Firmware archive — \(entries.count) file(s) in \(archive.directory.path)\n")
    for fw in entries {
        print("\(fw.deviceID.padding(toLength: 24, withPad: " ", startingAt: 0)) \(fw.version.padding(toLength: 8, withPad: " ", startingAt: 0)) md5 \(FirmwareFingerprint.fingerprint(of: fw))")
    }

case "fingerprint":
    guard args.count > 1 else { fail("usage: boltctl fingerprint <dump.bin>") }
    let dump = try Data(contentsOf: URL(fileURLWithPath: args[1]))
    let archive = FirmwareArchive()
    guard !archive.entries().isEmpty else {
        fail("the firmware archive is empty — nothing to match against. Download or add firmware first.")
    }
    if let m = FirmwareFingerprint.identify(dump: dump, archive: archive) {
        print("""
        Match        \(m.deviceID) \(m.version)
        Firmware     \(m.name)
        Found at     app offset 0x\(String(m.appOffset, radix: 16)) in the dump
        """)
    } else {
        print("""
        No match. The dump does not contain any firmware version in the archive
        (\(archive.entries().count) known). It may be a version Godox no longer
        hosts and Bolt never cached, or the dump's layout differs.
        """)
    }

case "changelog":
    guard args.count > 1 else { fail("usage: boltctl changelog <device> [--since Vx.y]") }
    let device = args[1]
    let since = args.firstIndex(of: "--since").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
    if args.contains("--since"), since.flatMap(DeviceRecord.normalize) == nil {
        fail("Supply a version such as --since V1.17")
    }
    let archive = FirmwareArchive()
    guard let pdf = archive.changelogPDF(forDeviceID: device) else {
        fail("no changelog PDF archived for \(device). It is cached when you download firmware.")
    }
    var entries = Changelog.entries(pdf: pdf)
    if entries.isEmpty { fail("could not read a version table from \(pdf.lastPathComponent).") }
    if let since {
        let floor = FirmwareVersion(since)
        entries = entries.filter { $0.version > floor }
        if entries.isEmpty {
            print("Nothing newer than \(since) in archived notes."); exit(0)
        }
        print("Changelog for \(device) since \(since):\n")
    } else {
        print("Changelog for \(device) (\(entries.count) versions):\n")
    }
    for e in entries {
        let head = e.date.map { "\(e.versionRaw)   \($0)" } ?? e.versionRaw
        print(head)
        // Wrap notes to a readable width.
        var line = "  "
        for word in e.notes.split(separator: " ") {
            if line.count + word.count > 78 { print(line); line = "  " }
            line += word + " "
        }
        if line.trimmingCharacters(in: .whitespaces).count > 0 { print(line) }
        print("")
    }

case "generations":
    for g in Generations.all {
        let status = g.matches.isEmpty ? "not yet implemented" : "iT32 and iT30Pro S V1.07 writes · experimental models require the app"
        print("""
        \(g.name)  [\(status)]
          \(g.summary)
          \(g.knownDevices.count) known devices
        """)
    }

default:
    // Exit non-zero so a caller can tell "unknown command" from real output —
    // a stale binary must not look like a successful run.
    FileHandle.standardError.write(Data(("unknown command: \(command)\n\n" + usage + "\n").utf8))
    exit(2)
}

} catch { fail(error.localizedDescription) }
