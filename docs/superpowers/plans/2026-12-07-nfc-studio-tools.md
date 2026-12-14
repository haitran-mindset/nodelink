# NFC Studio Tools Implementation Plan

**Goal:** Add advanced tag/memory inspectors, offline data tools and six generic NDEF writer formats.

**Architecture:** Pure Dart core utilities handle byte conversion, NDEF wire parsing/encoding, standard record construction and dump serialization. NFC feature widgets manage input, preview, inspectors and export. nodelink device identity remains an optional explicit project format.

**Tech Stack:** Existing Flutter/Riverpod/NDEF stack; share_plus and cross_file for user-triggered file exports through the OS share sheet.

**Approved scope:** Text, URL, JSON, Wi-Fi, vCard, raw HEX. Offline HEX/ASCII/Decimal conversion, NDEF analysis and dump export. No Classic memory writes or automatic tag formatting. Native capability reports must distinguish unavailable from unknown.

- [x] Add bounded byte conversion, NDEF wire codec, standard writer factories and dump JSON/text serialization with meaningful failure tests.
- [x] Expose native protocol/Classic support in tag metadata; show NDEF write status and capacity without inferring unsupported hardware features.
- [x] Extract a memory inspector with sector/block statuses and HEX/ASCII/Decimal views; include sectors not attempted.
- [x] Add a generic writer form with preview, capacity information and validation before opening NFC. Keep explicit device JSON as an additional project format.
- [x] Add offline converter/NDEF analysis screen and user-triggered JSON/text dump file export; expose it from NFC Studio.
- [x] Test byte fixtures, malformed NDEF, writer formats, unread-state preservation and small-screen UI. Review changes, run make check and native builds.

NDEF analysis accepts complete unchunked messages and explicitly rejects chunked/reserved encodings. Raw HEX writer means binary payload in an NDEF record, not physical memory writes. Wi-Fi uses WSC open/WPA2-Personal credentials and vCard uses version 4.0 text/vcard. Export retains explicit null/unread data; no fabricated zeros or input keys.
