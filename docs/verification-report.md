# Verification report

## NFC history, dump import and saved comparison — 2026-12-11

NFC Studio now opens Scan history. Explicit Save scan stores validated snapshots
with names/notes, UTC timestamps and Scan/Imported origin. History persists in
application-private storage, serializes mutations and atomically replaces its
file. Limits are 50 entries / 8 MiB; invalid/corrupt storage is reported without
silently overwriting it. Authentication requests are not serialized. Dump bytes
can still contain sensitive data; saves are explicit and entries can be deleted.

A pure Dart importer accepts NodeLink nfc-dump v1 JSON, full Classic HEX and MCT
with established geometry, bounded to 512 KiB. It rejects duplicate/wrong-sector
addresses, invalid bytes, inconsistent geometry and false complete statuses.
Unknown/masked blocks remain unread, and NDEF previews are rebuilt from raw data.
The saved-detail screen reuses Memory Map and Data Tools; Compare can load both
slots from history or newly imported files without starting an NFC session.
Historical/imported capability labels do not claim current phone measurements.

Verification: `make check` passes formatting, analyzer and all 215 tests (31 new
parser, persistence and UI tests). Coverage includes restart persistence,
concurrent saves, corrupted files, history limits, MCT 4K addressing, partial
bytes, CRUD/search, import failure, saved map/tools navigation, saved comparison,
and narrow large-text layouts with keyboard in light/dark themes. Both
`make build-apk dev` and `make build-ios-simulator dev` succeed. Independent
source review found no important issue; its newline finding and test-detected
layout overflows were corrected. `path_provider` 2.1.6 was already locked and is
now a direct dependency. Native file picking and NFC were not exercised on a
physical phone; no browser or image previews were used.

## Read-only NFC source / target comparison — 2026-12-11

NFC Studio now opens a dedicated Compare tags screen with independent in-memory
source/target reads. It reuses the latest read as source, accepts a factory or one
known A/B key, clears credentials after each attempt, cancels on leaving and
invalidates a replaced snapshot before scanning. No Classic writes, UID changes,
key search or access-reader authentication were added.

The reusable core validates geometry and returned blocks, rejects duplicates,
wrong addresses and malformed bytes, handles 4K upper sectors, and excludes
trailer key slots from equality. Unread bytes remain unknown. The UI shows
reported technical properties, coverage and per-sector block differences with
colored HEX and highlighted changed bytes. Gen2 and writable UID remain unknown;
matching layout is explicitly separate from reader acceptance.

Verification: formatting, analyzer and all 184 tests pass, including 14 new
comparison tests for partial data, different families/layouts, UID lengths,
masked-key positions, invalid data, 4K addressing, scan replacement/cancellation
and narrow large-text layouts in both themes. Android debug and iOS simulator
builds pass. Independent read-only review found no important issue. Physical NFC
reading and reader acceptance were not verified. No browser or image previews.

## Unified BLE Connect and pairing policy — 2026-12-10

Device details now has one Connect action with connecting/pairing/discovering
stages. Manual Pair device and MTU diagnostics live under collapsed Advanced /
Security and require a connection. Automatic policy is the per-device provider
default; Required explicitly bonds before discovery on adapters that support it
(Android). iOS stays OS-managed; unsupported explicit pairing fails clearly.
No app PIN form or fabricated paired/authenticated state was introduced.

BleService.connectAndDiscover cleans failed setup, checks connection generations
and actual transport events, and prevents old setup completion from closing a
newer same-ID session. Pairing rejection is not retried as a connection attempt.
The original connect/reconnect APIs remain available.

Verification: formatting/analyzer and all 170 tests pass, including automatic vs
required sequencing, pairing refusal, native/user disconnection during setup,
discovery failure, same-ID supersession and UI retry availability. Android debug
and iOS simulator builds pass. Independent review found no blocker. Physical
pairing/passkey dialogs remain unverified. No browser or image previews used.

## Pinned selection header and grouped BLE scan filters — 2026-12-10

Selection sheets pin their heading/search above a separately scrolling option
list. Searchable sheets retain height while filtering. Keyboard layouts use more
available area and a compact header; if the controls still cannot fit, the
keyboard is dismissed while preserving the query. BLE device-name prefix now
lives inside Scan filters with UUID/manufacturer inputs; result search stays
separate and live.

Verification: format/analyzer and all 160 tests pass, including fixed heading and
search coordinates during scroll/filter, short keyboard viewports, query retention
and prefix input in the expanded filter group. Android debug and iOS simulator
builds pass; independent source review has no remaining blocker. No browser or
image previews were used.

## Simplified NFC actions and live BLE search — 2026-12-10

NFC Data Tools now exposes one Load scanned data action. Mixed scans choose NDEF
or Classic memory first; a memory block select is separated from Load by 16 px.
Export selects JSON/Text once, then offers only Save file and Share file. Both
still serialize the full scan and retain cancel/error/success handling.

BLE Discovery no longer passes its result-search query to the acquisition filter.
Search scanned devices filters retained discoveries locally by case-insensitive
name or device ID, during and after scanning. Clear restores discoveries without
rescanning; service/manufacturer remain explicit scan-time filters.

Verification: formatting/analyzer and all 155 tests pass. Coverage verifies mixed
scan loading and spacing, both export formats, save cancellation/retry, incoming
BLE discoveries while searching, searching after Cancel, name/ID matching and
unchanged scan call count. Android debug and iOS simulator builds pass. Independent
source review found no blocker. No browser or image previews were used.

## Shared compact select UI — 2026-12-10

All 12 dropdown usages now use controlled `AppSelect<T>` fields with consistent
Material styling, selected-value semantics, keyboard activation and a bounded
bottom sheet. Visible content is capped at 60% of available height / 440 logical
pixels. Lists with 8 or more options expose local search, clear and empty states.
The complete sheet content scrolls when the keyboard leaves little vertical room.
No dependencies or hardware behavior changed.

Verification: format/analyzer and all 153 tests pass; Android debug and iOS
simulator builds pass. Coverage includes selection of false, controlled updates,
cancellation, disabled/empty controls, search and distant items, keyboard activation,
320-pixel large-text light/dark and a 400-pixel landscape keyboard viewport.
Migrated writer, key, memory and data-tool interaction tests pass. Independent
review found no remaining blocker. No browser, screenshots or image previews used.

## Automatic Classic reads and compact Tag Memory — 2026-12-10

Read NFC now automatically reads supported MIFARE Classic memory with factory
Key A `FFFFFFFFFFFF`, retaining NDEF records on mixed tags. There is no memory
switch. Read options provide custom Key A/B; incomplete memory offers a custom-key
retry that scrolls to the form, including when the panel was recycled offscreen.
Write sessions never run automatic memory reads.

Tag Memory now displays one selected sector, compact previous/dropdown/next
navigation, block status grid and colored selectable bytes. Manufacturer, data,
value, Key A slot, access bits/GPB and Key B slot use distinct HEX colors. The
Color guide is collapsible. The inspector shares the same rendering; protected
key slots contain only returned bytes, never the authentication key.

Verification: formatting, analyzer and all 142 tests pass. Coverage includes
default-key auto reads, mixed NDEF/Classic, rejected sectors, key cleanup, custom
retry, colored field boundaries, 4K sector 39/block 255, large-text light/dark
layouts and format synchronization after closing a sheet. Android debug and iOS
simulator builds pass. Independent review found no remaining blocker. Physical
NFC hardware validation remains outstanding; no browser or image previews used.

## Independent QR Studio — 2026-12-10

Overview now opens `/qr`, with Scan/Create tabs. Camera scanning is QR-only and
explicitly started; unknown content remains raw. Inspection and creation support
Text, HTTP(S) URL, JSON, Wi-Fi and basic text vCard. The pure Dart payload codec
is reusable and independent of Flutter, device schemas, BLE and NFC. QR Studio
never opens URLs automatically or sends content to BLE/NFC.

PNG generation uses black modules, an opaque white background, a four-module
quiet zone and integer module sizes. Save PNG uses the native file dialog;
Share PNG uses the existing native share adapter with an iPad anchor. Form edits
and tab changes invalidate generated content. No history or backend is used.
Added dependencies: mobile_scanner 7.5.0, qr_flutter 4.1.0 and file_picker 13.6.1.
Android explicitly bundles its scanner model; APK inspection confirms model
assets. Native camera usage declarations are present on Android and iOS.

Verification: `make check` passes formatting, analyzer and all 133 tests. New
coverage includes codec escaping/Unicode/limits/malformed content, scan/copy,
create/save/share adapters and export failure/retry, narrow large-text light/dark layouts, opaque PNG
pixels/quiet zone, camera lifecycle, permission denial/retry and cancellation
while capture stop is pending. Android debug and iOS simulator builds pass.
iPhone simulator integration passes QR creation plus existing BLE/NFC/navigation
flows. Independent review found a capture/cancel navigation race and an
unsupported WPA3 label; both were corrected and reviewed again.

Limits: real camera recognition, permission dialogs and native save/share
endpoints still require physical-device verification. Simulator tests do not
prove optical scan performance. No browser agent, screenshots or image previews
were used. Save PNG targets the native Files/Documents picker, not automatic
photo-library insertion.

## NodeLink native identity and workspace — 2026-12-10

The app display name is `NodeLink`; the Dart package, IDE modules and physical
workspace folder are `nodelink`. The workspace is now
`/Users/df/HaiTran/Project-FE/core/nodelink`. Android namespace/application ID and
iOS bundle ID use `com.example.nodelink`; the iOS test target adds `.RunnerTests`.
Kotlin MainActivity moved to `com/example/nodelink`. The internal platform channel
remains `nodelink/platform` on both sides.

The original white Material `hub_rounded` logo on cobalt is restored in the app
and all launcher assets. `make brand-assets` uses Flutter's Material font,
macOS Swift/CoreText and Python/Pillow to regenerate SVG, PNG and Android vectors.
The Material icon license is included. No new Flutter dependencies were added.

Flutter caches were regenerated after moving the workspace. `make check` passes
format, analyzer and all 117 tests. Asset checks validate all 19 iOS icon slots
as correctly sized RGB PNGs and parse Android resource XML. Independent source
review found no important correctness issues; current documentation was updated.
Android debug build passes; APK badging confirms `com.example.nodelink`,
`NodeLink` and the adaptive launcher. The iOS simulator build also passes; its
built Info.plist confirms `com.example.nodelink` and display name `NodeLink`.
No image previews or screenshots were created.

Changing native IDs installs a separate app; existing app data and secure-storage
credentials from the former identity are not migrated.

## Grid, scan controls and Data Tools — 2026-12-10

Memory Map now uses a responsive Grid. Blue/orange/gray fills identify data,
sector-trailer and manufacturer roles; green/red borders and icons separately
identify read success and authentication/read failures. Sector and block selection
support HEX, ASCII, Decimal and Binary. Unread data remains explicitly absent.

BLE uses the shared 30-second duration for both the native scan timeout and the
application stop timer. BLE/NFC scanning has no linear progress bar; the same
primary button becomes Cancel scan/Cancel session while active.

Data Tools highlights Load scanned NDEF in a source card above the input. The
action remains visible but disabled without records. Input/output selectors
include Binary; one output format is displayed at a time. Export is collapsible.

Fresh verification: make check passes all 117 tests, formatting and analysis;
Android APK and iOS simulator builds pass; simulator navigation/offline analysis
integration passes. Tests cover actual application-timer timing through 29/30
seconds, scan subscription cancellation, same-button NFC cancellation, Grid and
sector details, Binary validation, source loading and export controls. Independent
review found no important issues. No screenshots or preview images were created.
Physical BLE/NFC devices and system share destinations were not revalidated.

## Memory Map sector dump — 2026-12-10

Replaced the colored block grid with a sector-oriented HEX dump matching the
provided display reference. Every row preserves its original sixteen bytes as
32 contiguous HEX characters, with block index and status. Unread rows show
hyphens; successful zero-filled reads remain zeros. Per-sector horizontal scrolling
preserves row boundaries at small widths/large text. Row details remain available.

Byte coloring distinguishes manufacturer, structurally valid value blocks, data,
Key A slot, access bits/GPB and Key B slot. A pure Dart helper validates value
redundancy and maps trailer offsets; roles take precedence over value detection.
The legend and field notes describe masked key slots. No authentication key is
inserted into returned data, and no edits or memory writes were introduced.

Fresh verification: make check passes all 111 unit/widget tests with clean format
and analyzer; Android debug APK builds. Tests cover value redundancy corruption,
trailer boundaries/colors, exact raw HEX versus unread placeholders, 4K geometry,
row details and narrow large-text layouts. Independent review found no issues.
The native iPhone preview was visually checked using clearly labeled sample data;
Menlo is used on Apple platforms to keep HEX columns monospaced. The
[preview screenshot](screenshots/memory-map-dump-preview.png) contains sample data,
not a physical scan. The temporary preview entry point is outside the project and
is not included in the production app.

Physical CUID hardware reading and system-share destinations were not revalidated.
Existing navigation integration was not rerun for this presentation-only change.

## NFC Studio progressive disclosure — 2026-12-10

Removed the repeated workspace introduction and always-visible scan guide. The
read screen prioritizes its primary scan action; Classic key controls live under
Read options, positioning help is a scrollable sheet, and offline tools use one
compact navigation row. Optional text-language input lives under Text settings.

Results initially show a tag/UID/outcome summary. Tag details, NDEF content and raw
records are collapsed independently. Memory Map remains directly accessible;
Inspect memory blocks opens the full sector list on its own route. Authentication
and read-interruption notices remain visible without opening technical details.
Write/memory outcomes do not misreport zero NDEF records when NDEF was not read.

Fresh verification: make check passes all 108 unit/widget tests with clean format
and analysis; Android debug APK builds; iPhone simulator navigation/offline analysis
integration passes; the normal iOS app builds and runs. The light-mode native
screen was inspected and [captured](screenshots/nfc-studio-light.png).
Tests cover collapsed defaults, reveal controls, key-error reopening, hidden raw
bytes/sector lists, persistent error notices, write-summary wording and large-text
help/results in narrow layouts. The help overflow was reproduced before adding
scroll support. Independent review of the fix reported no remaining findings.

No browser automation was used; agent-browser remains excluded by the user's
session preference. Physical NFC/tag behavior was not revalidated in this UI task.

## Memory Map and NFC Studio workspace

Added a reusable Classic geometry/status helper, a full sector/block map and a
block-detail sheet. Recognized geometry makes the map accessible from ordinary
tag metadata even before protected-memory reading; those blocks remain Not read.
NFC Studio now uses a compact read/write panel, separated tag/NDEF/memory result
cards and a dedicated offline-tools entry.

`make check` passes all 100 unit/widget tests with clean formatting and analysis.
Tests cover 1K and 4K geometry, the sector-32 boundary, manufacturer/trailer roles,
metadata-only navigation, byte-range and raw-data details, mixed read states, and
narrow large-text layouts in light/dark themes. A regression explicitly checks
that a block skipped after failed reauthentication is Not read, not Read failed.
Input-key handling, native read-only behavior and cancellation remain covered.
Independent review raised that status distinction; the fix was re-reviewed with
no important remaining findings. Android debug APK builds successfully.
The iPhone simulator navigation/offline-NDEF integration test passes, and the
normal iOS app builds and launches directly into NFC Studio. Its light-mode
screen was visually inspected and captured in
[the NFC Studio screenshot](screenshots/nfc-studio-light.png).

Physical CUID tag behavior is not established by these mock tests. Geometry/roles
do not imply write permission or recovery of protected key bytes. See
[NFC Studio](nfc-studio.md) for navigation and state definitions.

## Advanced NFC Studio tools

Added native protocol/capability details, NDEF writability/capacity, sector/block
memory views with HEX/ASCII/Decimal selection, offline conversion and NDEF wire
analysis, six standard NDEF writer formats, and user-triggered JSON/text dump
file export. Generic JSON remains schema-independent; NodeLink device JSON is an
explicit additional format. Core utilities remain independent of UI and sharing.

Fresh checks for this change:

- `make check`: clean formatting and analysis; all 92 unit/widget tests pass.
- `make build-apk`: Android debug APK builds with the new share plugin.
- `make build-ios-simulator`: normal iOS simulator app builds successfully.
- `make integration-test DEVICE=5E177F1D-86C0-4357-90C7-F5F0CF871834`: navigation,
  default writer form, offline NDEF analysis and theme flow pass on iPhone 17 Pro.
- Independent review findings were fixed and re-reviewed without remaining findings.

Tests cover six writer formats, Wi-Fi WSC TLVs, UTF-8/escaped/folded vCard,
NDEF wire fixtures, truncated/chunked/reserved/EMPTY headers, raw-byte conversion,
export payload/filename/origin, export failure, memory format switching, unread
sectors, native capability labels and narrow large-text layouts in both themes.
The EMPTY+IL regression was observed failing before the parser fix and passing
afterward. A keyboard API used only by widget tests was replaced with real focus
handling in the simulator integration test.

No physical NFC tag write, receiving-device Wi-Fi/vCard action or real system
share destination was validated. Export widget tests use a capturing exporter;
platform builds verify plugin integration. The existing nfc_manager Kotlin Gradle
Plugin migration warning persists. See [NFC Studio](nfc-studio.md) for supported
formats, raw HEX semantics, input limits and temporary export-file behavior.

## Reusable NFC core refactor

NFC sessions now return ordered, immutable record snapshots with TNF, type,
identifier, payload and independent decoding outcomes. Unsupported and malformed
records remain available as raw data. Generic NDEF message writes replace the
JSON-only core API; NodeLink owns JSON validation and identity selection.
Multiple identity candidates do not automatically enable onboarding.

Verification for this refactor:

- `make check`: formatting clean, analyzer clean, all 70 unit/widget tests pass.
- `make build-apk`: Android debug APK built successfully.
- `make build-ios-simulator`: iOS simulator app built successfully.
- Independent code review: no important findings.

New tests cover raw byte immutability, mixed record decoding, binary writes,
queued write snapshots, read-only/capacity rejection, empty writes, per-record
project parsing, ambiguous identities and binary record presentation. Existing
Classic memory, cancellation, key cleanup and non-NDEF fallback tests still pass.
The native dependency still emits the existing Kotlin Gradle Plugin migration
warning during Android builds. No dependency or native configuration was changed.
Physical NFC hardware and simulator integration tests were not rerun for this
refactor; builds and mock tests do not establish hardware compatibility.

See [NFC core](nfc-core.md) for reuse examples and breaking API migration notes.

## CUID / MIFARE Classic read fix

A non-NDEF tag now returns native discovery metadata instead of throwing the
former unsupported-NDEF error. Android NFC Studio includes a known-key Classic
memory mode with Key A/B selection and strict 12-hex-character validation.
The same user-supplied key is used across sectors; accessible blocks are displayed
as hex. UID rewriting, memory writes, formatting, and key guessing are excluded.

`make check` passes 57 unit/widget tests with a clean analyzer. Android debug APK
and iOS simulator builds pass with the native NFC APIs used by this implementation.
The existing iPhone simulator navigation/NFC writer/theme integration test also passes. Tests cover S50
1K's 16 sectors/64 blocks, 4K geometry, rejected sectors/blocks, partial dumps,
TagLostException, cancellation including late native completion, key-buffer/input
cleanup, non-NDEF fallback, and existing NDEF read/write behavior.

An independent review identified that a denied block should not stop the entire
dump. The fix marks that block unread, reauthenticates using the same key, and
continues. Native tag loss/timeout stops further I/O. Counts include only completed
reads, and no unread block is represented as zero-filled data.

The dependency does not expose an explicit Android TagTechnology.close operation.
Cancelling stops reader mode, invalidates the session and prevents subsequent app
I/O; it does not guarantee instant interruption of a native call already running.
Dart waits for individual Classic operations are limited to three seconds.

No physical CUID tag was available for this run. Mock tests and platform builds do
not prove a particular phone exposes MifareClassic or accepts a particular key.
Use the built APK on the actual phone/tag for hardware acceptance.

## NodeLink display name

The public app name is now NodeLink in the dashboard, application title, settings,
Android launcher label, and iOS display/bundle names. The Dart package remains
`flutter_core`; Android/iOS application identifiers and Platform Channels are unchanged.
The naming expectations in widget and integration tests were updated. `make check`
passes all 37 tests, and native label/identifier checks pass. Android debug APK
and iOS simulator builds also pass; the built APK and iOS app both report NodeLink
as their display name. Overview screenshots have been refreshed with the new name.

## Latest UI redesign

The app now has a centralized light/dark cobalt theme, bottom navigation,
redesigned Overview/BLE/NFC/device/settings workflows, reusable status/empty/error
components, and focused dialogs/GATT cards. The global DEVELOPMENT banner has
been removed. Technical details are grouped into diagnostics and expandable
sections; underlying backend/authentication behavior remains explicit.

Verification on 2026-12-07:

- `make check`: formatter unchanged, analyzer clean, 37 unit/widget tests passed.
- iPhone simulator integration: overview → BLE → NFC writer → devices → settings,
  dark/light preference changes, and return to overview passed.
- Android debug APK and iOS simulator build passed.
- Actual overview screenshots inspected in light and dark modes.
- Narrow-screen/large-text testing and review found heading/action-row overflows;
  these were corrected with flexible/wrapping layout and regression coverage.

Screenshots: `docs/screenshots/overview-light.png` and
`docs/screenshots/overview-dark.png`. No new dependencies were added.
The simulator does not provide physical BLE/NFC acceptance evidence.

## Scope

The latest update renames the application to `flutter_core`, migrates BLE to
`flutter_blue_plus` 2.3.16, translates application/native/documentation content to
English, and improves formatting and GATT presentation readability.

The Android application ID is `com.example.flutter_core`; the iOS bundle ID is
`com.example.flutterCore`. Platform Channel names and Dart imports are synchronized.
The changed platform identifiers represent a separate app installation and do not
migrate existing credentials.

## Previous migration verification

Verified on 2026-12-07 using Flutter 3.47.1, Dart 3.13.1, and Xcode 27.2.

| Check | Result |
|---|---|
| flutter pub get | Passed; the previous BLE plugin is absent from pubspec.lock |
| dart format . | Passed; 29 Dart files checked, no remaining formatting changes |
| flutter analyze | Passed; no issues found |
| flutter test | Passed; 23 unit/widget tests |
| flutter build apk --debug | Passed |
| flutter build ios --simulator | Passed |
| Integration navigation on iPhone 17 Pro simulator | Passed; 1 test |
| Info.plist / Runner.entitlements validation | Passed |
| Source scan for former app/package names and Vietnamese text | No matches in maintained source, tests, native configuration, and docs |
| Physical BLE/NFC verification | Not performed |

Build outputs:

- `build/app/outputs/flutter-apk/app-debug.apk`
- `build/ios/iphonesimulator/Runner.app`

The Android build retains an upstream warning about the current nfc_manager
Kotlin Gradle Plugin integration. The build succeeds; no dependency patch or
unrelated upgrade was introduced.

Two new test issues were corrected before final verification: record assertions
now compare nested byte lists explicitly, and mock stream controllers use broadcast
semantics so closing an unused test stream does not wait for a listener.

## Implementation changes

- Added `BleAdapter` and the real `FlutterBluePlusAdapter` implementation.
- Added app-owned discovery and connection models.
- Migrated scan, connection, GATT, notifications, MTU, and bonding to plugin APIs.
- Kept plugin characteristic objects to preserve duplicate UUID instance identity.
- Replaced custom Android bonding code with plugin bonding, retaining the API-level channel.
- Translated UI labels, errors, permission descriptions, tests, and all project docs.
- Separated GATT action handlers from layout; grouped imports and spaced members.
- Set 80-column formatting with intentional trailing commas preserved.
- Cancel in-flight native connections with `disconnect(queue: false)`.
- Wait for old connection work to settle before allowing a replacement attempt.
- Disconnect when leaving the device screen and invalidate any pending retry.

An independent review identified the native cancellation and route-cleanup issues;
both were fixed and covered by regression tests. The follow-up review found no
additional concrete issue in those changes. Review does not substitute for hardware
testing.

No Git repository exists in this workspace; no commits or pushes were performed.
Generated build outputs and plugin registrants are updated by Flutter tooling.

## Remaining limits

Physical BLE/NFC devices and a vendor firmware specification have not been provided.
Authenticated onboarding, firmware configuration, framing/correlation, and backend
registration still require their actual contracts. No business API endpoints,
credentials, MQTT broker, or topic schema are invented.

Some GATT interaction state remains local to widgets. Raw NFC APDU, UTF-16 Text,
complete product state machines, network
reachability, and a full custom animation system remain outside this update.
Release signing, provisioning, and example application IDs must be configured for
real distribution. The FlutterBluePlus license must match actual intended use.

See README.md and the setup/testing guides for running and physical acceptance.
