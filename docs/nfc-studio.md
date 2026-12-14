# NFC Studio and offline tools

## Inspect a tag

Choose **Read tag**, then use **Read NFC**. The main screen keeps the scan action
and compact History, Compare and Data Tools links visible. Positioning guidance is available from
the **Scan help** icon instead of repeating long instructions on the page.

The scan result initially shows tag type, UID and the main outcome. Expand
**Tag details** for protocols, technologies, NDEF capacity/writability, Classic
capability and radio details. Expand **NDEF content** for decoded records, then
**Raw record** for TNF, type/identifier bytes and original payload. Native unknown
capabilities remain **Not reported**. A write outcome does not claim a record
count without reading the tag again.

Classic memory is read automatically on supported Android phones using the
factory default key. For another known key, expand **Read options**, choose
**Custom key**, select Key A/B and enter 12 HEX characters. Invalid keys reopen the
options so their inline error can be corrected. After a memory scan, choose
**Inspect memory blocks** to open the sector/block list on its own screen.
The format selector changes between HEX, printable ASCII and unsigned decimal
bytes. ASCII replaces non-printable bytes with dots without changing results.
Read, failed, denied and never-attempted states remain distinct; unread bytes are
never replaced by zeros. Memory authentication/interruption notices stay visible
in the result summary, even while details are closed.

## Overall memory map

After scanning a tag with a recognized Classic layout, choose **Open memory map**
in the **Memory structure** result card. A protected-memory scan is not required
to view physical geometry: without a dump, all blocks are explicitly **Not read**.
If the phone does not report a supported geometry, no map is invented.

The map uses a responsive grid. Background color encodes physical role: blue for
data, orange for sector trailers, gray for manufacturer blocks. Border and status
icon encode reading independently: green for read, red for authentication/read
failure, neutral for unread/interrupted. Labels and counts provide the same
information without relying on color. Selecting a sector opens all its blocks;
selecting a block opens its own details. Both support HEX, ASCII, Decimal and Binary.
No unread data is replaced with zeros; roles do not imply write permissions.

Classic 1K has 16 four-block sectors/64 blocks/1024 bytes. For 4K, sectors 0–31
have four blocks and sectors 32–39 have sixteen, for 256 blocks/4096 bytes.
The last block of each sector is its trailer. Geometry follows the existing
native Classic reader and [Android Classic reference](https://developer.android.com/reference/android/nfc/tech/MifareClassic).

The NFC Studio read/write workspace uses a compact scan panel and a single
result summary with progressively disclosed details and memory navigation. Offline tools remain
a separate entry below the scan/results. Existing key handling and native session
cancellation remain active.

## Write NDEF

Choose **Write tag**, select a data type, enter the fields and use **Preview NDEF**
to inspect encoded size. Text language settings are under **Text settings**.
**Write NDEF to tag** validates the input again, then
opens the NFC session and checks tag capacity/writability. Writing replaces the
existing NDEF message; it does not format the tag or write Classic physical blocks.

| Format | Representation and validation |
| --- | --- |
| Text | UTF-8 well-known Text record, language code, 1–4096 UTF-8 text bytes. |
| URL | HTTP/HTTPS well-known URI record with a complete host. |
| JSON | Generic valid JSON in `application/json`; no nodelink schema required. |
| Wi-Fi | WSC `application/vnd.wfa.wsc`, Open or WPA2-Personal, SSID up to 32 UTF-8 bytes; WPA2 password 8–63 ASCII characters or 64 HEX digits. |
| vCard | `text/vcard` version 4.0, required contact name and optional phone/email; escaped values and folded UTF-8 lines. |
| Raw HEX | Binary payload in a MIME NDEF record, default `application/octet-stream`; complete HEX byte pairs required. |
| Device JSON (nodelink) | Explicit optional project format retaining version-1 device identity validation. |

Wi-Fi preview shows encoded size without exposing the password. Its input and
preview are cleared after the write attempt or format change. WSC credentials on
a tag are readable by anyone able to read that tag. Receiving-device handling of
Wi-Fi/vCard/URL records varies; writing a record does not guarantee automatic
connection, contact import or URL opening. No such actions occur in nodelink.

## Data Tools

Open **Data Tools** from NFC Studio. The highlighted **Scanned data**
card exposes **Load scanned NDEF** at the top. It is disabled with an explanation
when no NDEF records are available. Conversion and analysis work offline.
Input/output format selectors include Binary; one output is shown at a time.
Export controls are under **Export tag dump**.

- Convert HEX, ASCII, per-byte Decimal or eight-bit Binary input. HEX accepts spaces/colons;
  decimal accepts spaces/commas with values 0–255. ASCII input accepts 0–127.
- Analyze a complete NDEF message in any input representation, or load scanned
  records. View each record's TNF, type, identifier, payload and decoding outcome.
  Re-encoding scanned records preserves logical fields, not the original wire
  encoding flags/short-record choices.
- Copy converted output. ASCII output is a lossy printable preview.
- Export the last tag scan as a real JSON/text file using the system share sheet.
  Select a local destination supported by the OS if a local file is desired.
  The app does not assert that a file was saved after the share sheet closes.

Input is bounded to 64 KiB and 256 NDEF records. The analyzer rejects truncated
messages, invalid begin/end/EMPTY flags, reserved types and chunked messages.
A raw Classic memory dump may contain directory/TLV/authentication data and is
not necessarily an NDEF wire message; analysis does not guess offsets or keys.

Exports retain original record bytes and explicit read/unread memory status.
Input authentication keys are excluded. Exported files may still contain private
tag payloads. `share_plus` creates temporary cache files to hand them to the OS;
normal scans do not automatically export or upload anything. There is no database.

## Reuse and references

Byte conversion, NDEF wire codec, record factories and dump serialization are pure
Dart core utilities exported by `core/services/nfc/nfc.dart`. UI, sharing and
nodelink identity validation remain outside core.

Protocol mapping follows [Android NFC technologies](https://developer.android.com/reference/android/nfc/tech/package-summary),
[Apple NFCMiFareTag](https://developer.apple.com/documentation/corenfc/nfcmifaretag),
and [NXP MIFARE identification](https://www.nxp.com/docs/en/application-note/AN10833.pdf).
Wi-Fi TLVs follow the [Android WSC implementation](https://android.googlesource.com/platform/packages/apps/Nfc/+/refs/tags/android-cts-14.0_r11/src/com/android/nfc/NfcWifiProtectedSetup.java).
vCard uses [RFC 6350](https://www.rfc-editor.org/rfc/rfc6350.html).
File handoff uses [share_plus](https://pub.dev/packages/share_plus).

During BLE/NFC scanning, the primary action becomes Cancel in the same position;
there is no separate scan progress bar. BLE uses one shared 30-second limit in
both application timer and native adapter. NFC remains a 30-second session.

## Scan history

Read a tag, open **Scan history**, then choose **Save scan**. Give the snapshot a
name and optional notes. Snapshots stay in the application-private directory
across app restarts; writes are explicit and atomic. The list supports name,
notes, UID and origin search, metadata editing and deletion. Limits: 50 entries,
8 MiB total, 80-character names, 2000-character notes. A full library refuses a
new save rather than silently evicting an existing entry. Corrupt history is
reported and is not overwritten by the next save.

Each entry records its timestamp and origin (**Scan** / **Imported**). Its detail
screen reuses tag inspection, Memory Map and Data Tools. Hardware capabilities
are historical/file metadata and are not rechecked. Authentication requests are
not serialized; actual dump bytes may still contain sensitive data.

## Import dump

**Import dump** uses the native file picker and rejects files larger than 512 KiB.
Supported text formats:

- NodeLink `nfc-dump` version 1 JSON (including records and partial Classic data).
- Raw Classic HEX containing exactly 20, 64, 128 or 256 complete 16-byte blocks.
- MCT text with consecutive `+Sector: N` headers for all 5, 16, 32 or 40 sectors;
  each sector contains 4 blocks, or 16 blocks for 4K sectors 32–39. Unknown block
  characters (`-` / `?`) keep the whole block unread. Represent missing sectors
  with their headers and unknown block lines; partial geometry is not guessed.

Raw HEX/MCT imports do not infer a UID or phone support from bytes. The importer
rejects duplicated/wrong-sector blocks, invalid bytes, contradictory read status
and inconsistent JSON geometry. NDEF previews are recomputed from raw records.
Use JSON for full export/import round trips; the descriptive NodeLink Text dump
is intended for reading and is not accepted as an import format.

## Compare saved data

Open **Compare tags** and choose **Load saved source** / **Load saved target**.
The history picker can also import a dump. Select two entries without starting
an NFC session. Origin labels stay visible. Only compatible Classic geometry is
compared byte by byte; unread bytes and key slots remain outside equality claims.
Matching metadata/data does not establish CUID/Gen2 status, writable UID or
acceptance by an access reader.

### CUID UID editor

Open **Clone & Batch Copy → Change CUID UID**. The screen follows three steps:
read a card, edit its UID, then write and verify a compatible CUID card.
A complete block 0 from the source scan is prefilled. Otherwise tap **Read card**.
The selected target key profile supplies the sector 0 key and key type; these
settings are under **Card connection**.

When the reported UID is four bytes and matches the start of block 0, the
simple editor changes only UID bytes and recalculates BCC as XOR of those four
bytes, preserving the remaining bytes. See [NXP AN10927](https://www.nxp.com/docs/en/application-note/AN10927.pdf).
Invalid input disables writing. Unknown or other UID layouts use the advanced
16-byte editor, which writes bytes exactly as entered without BCC correction.
Incorrect raw bytes can make the card unreadable.

Writing requires a compatible Android MIFARE Classic phone and a CUID / Gen2
card supporting authenticated block 0 writes. Proprietary unlock commands are
not implemented. Every write reads back all 16 bytes for verification. Remove
and scan the card again after success to obtain its new UID. Clone/batch copy
and reset still preserve block 0.
