# NFC payload

The core previews NDEF UTF-8 and UTF-16 Text, standard URI prefixes, JSON MIME and `text/*`
records. Every record retains its raw bytes and an independent decoding outcome,
including unsupported/binary or malformed records. The generic core writer accepts
NDEF messages; nodelink validates a version-1 device payload in its feature and
constructs JSON NDEF. See [NFC core](nfc-core.md) for project reuse and API migration. Tags must be writable and have sufficient capacity.
ISO14443/ISO15693 polling supports NDEF Type 2/Type 4 tags within OS/hardware limits.
Non-NDEF tags return discovery metadata instead of a generic unsupported-tag
error. Metadata includes native-reported UID, technology list, NDEF availability,
and Android MIFARE Classic geometry/ATQA/SAK when available. CUID rewrite capability
cannot be verified from ordinary discovery and is not inferred from the UID.
Raw APDU/ISO15693 commands are outside the scope of the NFC core.

## CUID / MIFARE Classic memory reads (Android)

In NFC Studio, choose Read tag and enable Read MIFARE Classic memory. Select Key A
or Key B and enter one known 12-hex-character key (6 bytes). The same supplied key
is used for each sector. No key guessing, automatic formatting, UID changes,
sector-trailer changes, or block writes are performed by this read mode.

Memory is read inside the active native NFC session. S50 1K has 16 sectors and
64 blocks; returned blocks contain 16 bytes each. Standard larger Classic geometry
is bounded to 40 sectors/256 blocks. Authentication failures are reported per
sector, and block failures remain explicitly unread instead of fabricated bytes.
Android IOException may represent access restrictions or an I/O problem; the app
reauthenticates with the same key for the next block. Tag loss, operation timeout,
and session cancellation stop the read, preserving completed data when available.

Counts distinguish fully read sectors from individual blocks read. Sector trailers
are displayed as returned by the tag; protected key bytes are not recovered.
The input key is not stored or logged, is excluded from results, and mutable key
buffers/input are cleared after the scan. Dumps remain only in Riverpod memory.

Android hardware must expose MifareClassic for protected memory access. If it only
reports NFC-A, metadata can still be displayed but Classic memory reads are unavailable.
iOS does not use the Android Classic reader. NDEF writing remains separate and
requires a writable NDEF interface; non-NDEF tags are never automatically formatted.

```json
{
  "version": 1,
  "deviceId": "NODE-0001",
  "deviceType": "NODE",
  "serialNumber": "SN000001",
  "bleServiceUuid": "0000180a-0000-1000-8000-00805f9b34fb"
}
```

The UUID is a syntactically valid development example, not a vendor protocol.
Validation limits input to 4096 UTF-8 bytes, requires version 1, nonempty String
fields of at most 128 characters, and a full service UUID. Control characters are
rejected. Unknown versions and malformed data fail explicitly.

Sessions time out after 30 seconds and support cancellation. Cleanup stops the
native session in `finally`. `NfcController` exposes idle/loading/success/error
through Riverpod and ignores duplicate scan actions while busy.
The app does not automatically open URIs read from tags. Neither NFC UID nor plain
NDEF contents are sufficient authentication evidence.

Cancellation prevents new memory I/O and ends the reader session. The current
plugin has no public explicit TagTechnology.close API, so an operation already
running natively may settle after cancellation. Individual Dart operation waits
are capped at three seconds. This is not a claim of immediate native cancellation.

NFC Studio now also offers generic Text, URL, JSON, Wi-Fi, vCard and raw HEX
NDEF writers. The version-1 identity above applies only to the explicit
**Device JSON (nodelink)** option and onboarding parsing. See [NFC Studio](nfc-studio.md).
