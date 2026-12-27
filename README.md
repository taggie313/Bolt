# Bolt

A native macOS firmware updater for Godox flashes. Bolt includes a SwiftUI app, the `boltctl` command-line tool and the GodoxKit Swift library. It runs on Apple silicon and Intel Macs with macOS 13 or later. No Rosetta required.

**Experimental beta · Standard iT32 only for firmware writes.** A previous build successfully wrote V1.17 to a standard iT32. This candidate still needs a hardware retest. A failed update can leave a flash unusable. Recovery is not guaranteed.

| Device | Coverage |
| --- | --- |
| Standard iT32 (G3) | Identification, firmware download, inspection and experimental writing |
| iT32R, special editions and other G3 devices | Catalog browsing and file inspection. USB identification is unverified. Writes disabled. |
| G1 and G2 | Unsupported |

Bolt is an independent project with no affiliation with Godox. Firmware and instruction PDFs are available from [Godox](https://www.godox.com/) and are excluded from this repository.

## Build from source

Use a Mac with Xcode 16 or later and its command-line tools. From the repository root run

```sh
swift test
./Scripts/bundle.sh
open build/Bolt.app
```

The build creates a locally signed universal app. You can copy it to Applications. No device is needed to build or run the tests.

## Check before updating

1. Check the exact model, edition and installed version on the flash. Follow Godox's model-specific instructions for power and USB update mode. Close other updater apps and connect only one device with a reliable data cable.
2. Compare the detected model and proposed version with the device. Stop if the edition is uncertain, even if Bolt reports iT32. Choose **Get Latest from Godox** or select an official, extracted `.bin` file. The embedded MD5 checks for corruption. Anyone modifying an image can also change its digest, so use only trusted downloads.
3. Review the selected filename before confirming. Keep the Mac powered and awake, the lid open and the cable connected until the transfer finishes. Restart the flash as instructed by Godox and verify its version on the device.

Bolt cannot read the installed version over USB. **Last flashed** records a completed transfer on this Mac. Updates performed elsewhere can make that record stale. A catalog listing alone does not establish compatibility.

## Command line

These examples do not write to a flash.

```sh
swift run boltctl catalog iT32
swift run boltctl inspect /path/to/firmware.bin
swift run boltctl history
swift run boltctl sweep
swift run boltctl changelog iT32 --since V1.17
swift run boltctl --help
```

The changelog command extracts entries from an archived instructions PDF when one is available and readable. Some archives contain only firmware. Sweep compares the live catalog with local history.

## Privacy and reports

Bolt fetches the G3 catalog from www.godox.com and downloads selected archives from Godox. Device history (including USB serial numbers), firmware and PDFs stay under `~/Library/Application Support/Bolt/`. Downloads may also leave temporary files. Bolt does not send device history to Godox.

For a bug report, include the Bolt version, macOS version, Mac architecture, exact model and edition, firmware version and the step that failed. Redact serial numbers, personal paths and identifying screenshots. Please omit firmware, dumps and raw USB captures. See [security reporting](SECURITY.md) for issues that could cause an unsafe write.
