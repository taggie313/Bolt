# Changes

## 0.1.0-beta.1 (unreleased)

- Check previously connected flashes for newer releases and read release notes without USB.
- Download first, review the target and file source, then explicitly approve installation. Keep transfer results visible after disconnect.
- Browse the Godox G3 catalog and inspect firmware in a native Mac app or with boltctl.
- Download and archive firmware and available instructions. Extract version history from supported PDFs.
- Compare catalog versions with the last transfer recorded on this Mac.
- Support the standard iT32 and the exact Godox V1.07 file for iT30Pro S. Check device identity, container name, payload length and embedded digest before transfer.

Hardware tests on earlier builds confirmed iT32 V1.17 and iT30Pro S V1.06 → V1.07. The latter stayed on Upgrade until disconnect and restart. Verify the version on the flash after any transfer.
