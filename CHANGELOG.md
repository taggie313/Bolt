# Changes

## 0.1.0-beta.5

- Open an illustrated update-mode guide from the waiting screen or a previously connected flash. See which control or USB port to use on the iT32, iT32R, iT30Pro, V480 and V1 mid.
- Follow live USB detection and check the detected model against the guide. Choosing a guide has no effect on firmware selection or write eligibility.
- The guides are based on Godox documentation. They have not been tested on hardware for this release. The V480 connection sequence and required power state are unverified. Support tiers are unchanged.

## 0.1.0-beta.4

- Request exclusive USB access. Guard against ordinary quit and window close during transfers.
- Keep the target and current version visible, flag untested iT32 versions and require consent for known or possible downgrades. Pin all three reviewed iT32 files.
- Mark transfers unfinished before writing from the CLI and prevent idle sleep. Require fresh confirmation for units without a serial number.
- Identify the original flash in delayed reports without uploading serials or overwriting later version corrections.
- Clarify experimental file rejection and distinguish reporting storage and delivery errors.

## 0.1.0-beta.3

- Confirm or correct the installed version from Device Info, including for previously connected units. A transfer alone leaves the version unconfirmed.
- Compare cumulative Godox notes with the confirmed version and selected target. Match instruction PDFs by exact model.
- Separate catalog availability from eligibility for installation and flag downgrades in review.
- Include a failure category in experimental reports and maintainer alerts. USB serial numbers remain local.

## 0.1.0-beta.2

- Show Verified, Experimental and Unsupported status for connected and remembered flashes.
- Allow 16 experimental G3 models with exact file checks and explicit opt-in. Require a success or failure report before another experimental install.
- Save pending results across launches and retry delivery on request.

## 0.1.0-beta.1

- Check previously connected flashes for newer releases and read release notes without USB.
- Download first, review the target and file source, then explicitly approve installation. Keep transfer results visible after disconnect.
- Browse the Godox G3 catalog and inspect firmware in a native Mac app or with boltctl.
- Download and archive firmware and available instructions. Extract version history from supported PDFs.
- Compare catalog versions with the last transfer recorded on this Mac.
- Support the iT32 and the exact Godox V1.07 file for iT30Pro S. Check device identity, container name, payload length and embedded digest before transfer.

Hardware tests on earlier builds confirmed iT32 V1.17 and iT30Pro S V1.06 → V1.07. The latter stayed on Upgrade until disconnect and restart. Verify the version on the flash after any transfer.
