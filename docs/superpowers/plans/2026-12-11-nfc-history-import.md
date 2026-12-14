# NFC history, import and saved comparison implementation plan

**Goal:** Persist named NFC read snapshots, import JSON/HEX/MCT dumps and compare stored entries without scanning again.
**Architecture:** A pure Dart dump parser in core; an application-private atomic file repository with injected directory for tests; Riverpod repository provider; history/detail UI reused as the comparison picker. Existing Memory Map, result card and Data Tools consume restored snapshots.
**Tech stack:** Flutter/Dart, Riverpod, file_picker 13.6.1 and existing locked path_provider 2.1.6 promoted to a direct dependency.
**Approved scope:** User accepted Scan History + Import dump + comparison from saved data. Explicit Save scan; editable names/notes; origin and timestamp always visible. Imported metadata is unverified. No device enrollment, Classic writes, UID changes or key discovery. Authentication requests are never persisted. Stored dump bytes may contain sensitive data; save only on request, support deletion.

- [x] Implement bounded strict dump parsing: native nfc-dump v1 JSON, complete raw Classic HEX and MCT sector blocks (unknown bytes stay unread). Validate geometry, unique sectors/blocks, status, record sizes and byte limits. Recompute NDEF previews from raw bytes.
- [x] Implement bounded local history with atomic replacement, serialized mutations, schema validation and corruption errors without silently overwriting data. Support add/update/delete and app restart.
- [x] Add Scan history entry, save/import/search/detail/edit/delete UI and picker mode; open existing Memory Map/Data Tools from saved data. Add per-slot Load saved in Compare, preserve origin labels and reject late picker results after disposal.
- [x] Focused parser/storage/widget tests, full format/analyze/test checks, read-only independent review, native builds and docs. No Git mutations, browser automation or image preview.

## Verification result

`make check`: formatter clean, analyzer clean, 215 tests passed. 31 new tests
cover parser, persistent repository and UI flows. Android debug development and
iOS simulator development builds pass. Read-only independent review found no
important issue after fixing its newline finding; large-text/keyboard tests pass
after replacing fixed history layout with a scrollable list and wrapped actions.
Physical NFC and native file picking remain unverified.
