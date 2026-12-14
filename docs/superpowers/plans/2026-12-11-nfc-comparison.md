# NFC source and target comparison

**Goal:** Read-only source/target scans, structural comparison and explicit read coverage.
**Architecture:** Pure Dart comparison models in core; a dedicated NFC feature screen owns two in-memory snapshots and uses existing NfcService for reading. Reuse AppSelect, colored byte rendering and dump geometry. No new dependencies.

## Approved scope

Compare reported chip family/type, UID and UID length, protocols, ATQA/SAK, geometry, NDEF access and returned Classic blocks. Do not infer CUID/Gen2, writable UID, recovered keys or acceptance by an access reader. Never write, format or modify a UID. Unknown/unread bytes remain unknown. Authentication key slots are excluded from equality claims even if Android returns bytes there.

## Steps

- [x] Add immutable comparison results, validated Classic read coverage and block/byte differences under `lib/core/services/nfc/nfc_tag_comparison.dart`. Match only shared geometry; reject duplicate, malformed or wrong-address block data as unread. Add focused tests for partial/all-zero data, key slots, family/geometry mismatch, UID lengths, unknown metadata and 4K sectors.
- [x] Add NFC comparison screen and report widgets. Read source/target with factory or one supplied key, clear key after each attempt, cancel on leaving and retain the other snapshot. Start with the latest read as source when opening from NFC Studio. Failed replacement scans must not leave a stale result in that slot. Add compact sector selection and colored, highlighted changed bytes.
- [x] Add an NFC Studio entry point. Test two captures, replacement/cancel, partial reads, narrow large-text themes and comparison visibility. Run format/analyzer/tests, native builds and independent source review. Record physical NFC limitations without screenshots or browser automation.

Execute inline. No Git mutations or external publishing authorized.

## Verification

14 focused comparison tests; project check totals 184 tests. Android debug and
iOS simulator builds succeeded. Independent source review found no important
issue. Physical NFC verification remains pending; no browser/image previews.
