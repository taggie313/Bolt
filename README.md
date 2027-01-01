# Bolt

A native macOS firmware updater for Godox flashes. Bolt includes a SwiftUI app, the `boltctl` command-line tool and the GodoxKit Swift library. It runs on Apple silicon and Intel Macs with macOS 13 or later. No Rosetta required.

**Public beta.** Hardware checks used earlier builds. A failed update can leave a flash unusable. Recovery is not guaranteed.

| Support | Models and firmware |
| --- | --- |
| Verified | iT32 (exact V1.16, V1.17 and V1.18 files only, V1.17 tested on hardware) and iT30Pro S (V1.06 → V1.07 confirmed, V1.07 file only) |
| Experimental | iT30Pro C/N/F V1.02, O/L V1.01 · iT32R V1.02 · V480 C/S/F/O V1.03, N V1.04 · V1mid C/S/F/O V1.00, N V1.01 |
| Unsupported | All other devices. No writes. Use the source-built CLI for standalone G3 catalog browsing and file inspection. |

Experimental installs require the exact reviewed Godox file and explicit agreement in the Mac app. These models have not been tested on hardware. After transfer, restart and verify operation and version before reporting success. Use **Report result** for success or failure. Bolt sends the model, target version, outcome, failure category if applicable and a random report ID to bolt.elusive.net. Reports expire after 180 days. A pending report survives relaunch and blocks further experimental installs on this Mac until acknowledged. Verified installs remain available. If delivery keeps failing, retain the pending report and open a GitHub issue with your Bolt version and model. Omit serial numbers.

Bolt is an independent project with no affiliation with Godox. Firmware and instruction PDFs are available from [Godox](https://www.godox.com/) and are excluded from this repository.

## Build from source

Use a Mac with Xcode 16 or later and its command-line tools. From the repository root run

```sh
swift test
./Scripts/bundle.sh
open build/Bolt.app
```

Run `./Scripts/release.sh` for an app-only ZIP and SHA-256 file under `build/dist`. Public releases use Developer ID signing, notarization and stapling. Local builds default to ad-hoc signing. The build creates a locally signed universal app. You can copy it to Applications. No device is needed to build or run the tests.

## Check your flashes without connecting them

Units without a USB serial require fresh confirmation on every connection and are omitted from offline comparisons. Choose **Confirm version** on a connected flash or in **Previously connected**, then enter the version shown in Device Info. Bolt uses your confirmation for comparisons, including when the flash is disconnected. Older transfers start unconfirmed. Use **Edit** if you update with another tool.

Expand **What’s changed** to see Godox notes after your confirmed version through the selected target. **Show full history** includes other available versions. Bolt combines the catalog with locally saved instructions, so missing PDFs or incomplete tables can leave gaps. A newer catalog release may be ineligible for installation. The model, version and actual file must all pass review.

## Check before updating

1. Check the exact model, mount and installed version on the flash. Choose **How to enter update mode** on the waiting screen or beside a remembered flash. Follow the highlighted controls. If your layout differs, stop and check Godox’s instructions for your exact model. Close other updater apps and connect only one device with a reliable data cable.
2. Stop if the model or mount is uncertain. Click **Download** beside the version you want. Bolt checks the file and opens a review without writing to the flash.
3. Check the model, version and source in the review. **Cancel** keeps the checked file ready for review until you change the connection or file. Confirm the physical model and battery charge. Only **Install** starts the transfer. Keep the Mac powered and awake, the lid open and USB connected until the transfer finishes.
4. After a successful transfer, follow Godox’s restart instructions and verify the version on the flash. The result remains visible until you choose **Done**.

For a reinstall, use **Review saved** when available. **Other versions** lists compatible saved files and lets you select an extracted local `.bin`. Only use official downloads. The embedded MD5 checks for corruption and cannot establish authenticity.

Bolt cannot read the installed version over USB. A completed transfer stays unconfirmed until you restart and check Device Info. Use **Confirm version** to record what you see or mark a failed restart. Reporting success confirms the target locally only for a matching transfer from beta 4 or later with a serial number and no subsequent correction. Updates performed elsewhere can make that record stale. A catalog listing alone does not establish compatibility.

## Command line

The public ZIP contains the app only. Build boltctl from source. The CLI has no review sheet. Writes require --write and an additional --accept-version-risk when the installed version is unknown, the target is older, or the iT32 file is untested. Check the installed version and target yourself before using it. Only V1.17 has been tested on iT32 hardware, and every writable version requires its exact reviewed file.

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

For a bug report, include the Bolt version, macOS version, Mac architecture, exact model and mount, firmware version and the step that failed. Redact serial numbers, personal paths and identifying screenshots. Please omit firmware, dumps and raw USB captures. See [security reporting](SECURITY.md) for issues that could cause an unsafe write.
