# Reusing the NFC core

Import `lib/core/services/nfc/nfc.dart` from the application package. The module
has no Riverpod, UI, device identity, onboarding, backend or Matter dependencies.
It remains a source module in this Flutter project, rather than a separately
published package. A project adopting the folder must declare the existing
`nfc_manager`, `nfc_manager_ndef` and `ndef_record` dependencies and configure native
NFC permissions/capabilities as described in [Android setup](android-setup.md) and
[iOS setup](ios-setup.md).

## Read a tag

```dart
import 'package:nodelink/core/services/nfc/nfc.dart';

final nfc = NfcService();
final result = await nfc.session();
final tag = result.tag;

for (final record in result.records) {
  // Record boundaries and ordering are preserved.
  final status = record.decodingStatus;
  final text = record.text;
  final raw = record.payload;
  // Route these values to your project's parser or presentation layer.
}
```

`NfcSessionResult` contains tag metadata/capabilities, an immutable `records` list,
an optional Classic memory dump, a write outcome and an optional notice. A tag
without an accessible NDEF interface returns metadata and a notice, not an
unsupported-tag exception. `ndefAvailable` describes what this phone exposes;
it does not assert that all phones can read this tag.

Each `NfcNdefRecord` contains TNF, type, identifier, original payload bytes and
one decoding outcome:

| Status | Meaning |
| --- | --- |
| `decoded` | A UTF-8 or UTF-16 Text, standard URI, JSON MIME or `text/*` representation was decoded. |
| `unsupported` | No built-in text decoder applies, including binary records. |
| `malformed` | A supported representation contains invalid bytes or an invalid prefix/header. |
| `skipped` | Payload exceeds the 4096-byte preview limit; original bytes are retained. |

`text` is optional. `decodingIssue` explains an absent preview. These are record
outcomes, separate from native session/I/O errors. An unknown or malformed record
does not discard neighboring records. Raw lists are copied and unmodifiable.
JSON decoding here only means UTF-8 conversion: schema and JSON syntax validation
belong to the consuming project. URI contents are not opened automatically.
Textual MIME previews assume UTF-8; custom encodings require a project decoder.

## Write a generic NDEF message

```dart
import 'dart:convert';
import 'dart:typed_data';
import 'package:nodelink/core/services/nfc/nfc.dart';

final nfc = NfcService();
final result = await nfc.session(
  write: NdefMessage(records: [
    NdefRecord(
      typeNameFormat: TypeNameFormat.media,
      type: Uint8List.fromList(ascii.encode('application/octet-stream')),
      identifier: Uint8List(0),
      payload: Uint8List.fromList([0x01, 0x02, 0xFF]),
    ),
  ]),
);
```

The caller constructs protocol-valid records for its own format. Core snapshots
records before waiting for tag discovery, rejects an empty message, checks the
native writable flag and encoded message capacity, then writes the whole message.
Writing replaces the NDEF message; it does not append. It never formats a tag,
rewrites UID, or writes Classic blocks. `written` confirms the native write call
completed. Set `verifyAfterWrite: true` to compare the bytes read back from the
tag. The result reports `verified` separately and includes a notice when the
read-back fails or differs.

## Read Classic memory using a known key

```dart
final request = MifareReadRequest.fromHex(
  userSuppliedKey,
  keyType: MifareKeyType.a,
);
try {
  final result = await nfc.session(mifare: request);
  // Handle result.memory, including unread blocks and sector statuses.
} finally {
  request.clear();
}
```

This optional Android capability uses one supplied six-byte key across sectors.
No key guessing or recovery occurs. Keys are absent from results and cleared after
the session. See [NFC payload](nfc-payload.md) for hardware and cancellation limits.
Use `await nfc.cancel()` when leaving a screen or disposing the owner. Only one
session may run per service instance; projects should share an instance per NFC
owner rather than create competing sessions.

## Project-specific behavior and migration

nodelink's `features/nfc_scanning/application/nfc_controller.dart` validates and
constructs its device JSON records, and parses each record independently after
reading. Only one valid identity enables its BLE onboarding action. Multiple
valid identities keep all records visible but require a project selection policy.
Other projects can supply their own parsers without changing core.

API changes in this refactor:

- `NfcSessionResult.text` becomes `records`; select individual `record.text`
  or use `record.payload` for custom decoding. Do not concatenate records before parsing.
- `NfcService.session(write: String)` becomes `session(write: NdefMessage)`.
  Construct the MIME/Text/URI/binary records in the consuming feature.
- `NfcService.decode` moves to `NdefCodec.decodeText` for strict decoding;
  prefer `NdefCodec.inspect` to retain raw data and a per-record outcome.
- `NfcSessionResult` is no longer a const constructor because it snapshots its
  record collection.

BLE, registration, native app identifiers and existing Classic read requests
are unchanged by this NFC refactor.

## Standard factories and offline utilities

`NdefRecordFactory` builds UTF-8 Text, HTTP/HTTPS URL, generic JSON, WSC Wi-Fi,
vCard 4.0 and binary MIME records. `NfcDataTools` converts byte representations and
serializes dumps; `NdefWireCodec` parses/encodes bounded complete unchunked messages.
These utilities have no UI, sharing or hardware dependency. See [NFC Studio](nfc-studio.md)
for input limits, examples of supported formats and export behavior.

`MifareClassicLayout` is the shared physical geometry helper used by the map and
block inspector. It validates sector/block counts, maps global blocks to sectors
and roles, and resolves dump read statuses without inferring write permissions.
`NfcMemoryBlock.readFailed` distinguishes attempted block I/O failures from blocks
that remain unread without an attempted read.

## Restore and compare saved snapshots

`NfcDumpImporter.parse(text)` is a pure Dart bounded importer exported from
`core/services/nfc/nfc.dart`. It returns the same `NfcSessionResult` consumed by
memory layout, record inspection, Data Tools and `NfcTagComparison`. It accepts
native versioned JSON, full Classic raw HEX and MCT text. JSON previews are
recomputed from bytes. Missing data stays unread; malformed/ambiguous layouts are
rejected. Imported metadata is never a hardware capability measurement.

Persistence lives in the NFC feature's `NfcHistoryRepository`, outside the core.
It uses an application-private directory via `path_provider`, atomic file
replacement and serialized mutations. Projects can inject a directory for tests
or supply their own persistence boundary. History entries contain ID, name,
notes, UTC timestamp, Scan/Imported origin and a validated dump; they contain no
`MifareReadRequest`. Limits are 50 entries and 8 MiB total. Saves do not evict old
entries. Errors/corruption remain visible and are never treated as empty history.
