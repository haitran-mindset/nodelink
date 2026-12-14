# NodeLink

A Flutter application for Android and iOS with BLE discovery, connection and GATT
communication, NFC NDEF reading and writing, offline QR scanning/creation, and
integration boundaries for device
onboarding, a backend API, and MQTT. No local database or persistent business cache
is used.

## Requirements

- Flutter 3.47.1 / Dart 3.13.1, or a compatible SDK.
- Android SDK 37 and JDK 17 for Android builds.
- macOS and Xcode for iOS builds; a physical phone for BLE/NFC verification.
- An appropriate FlutterBluePlus license for the intended use.

## Run

```bash
flutter pub get
flutter run --dart-define=ENV=development --dart-define=BLE_LICENSE=commercial
```

The app display name is `NodeLink`; the Dart package and workspace folder are
`nodelink`. Android namespace/application ID and the iOS bundle identifier are
`com.example.nodelink`.
Replace these example identifiers and configure release signing before distribution.
Changing the identifiers installs a separate app rather than updating the former
app. Existing secure-storage credentials are not migrated between app identities.

`ENV=production` is the default. BLE/NFC use real plugins in both environments.
Production business operations fail explicitly until a backend repository is
configured. Development enables a labeled in-memory repository without simulated
hardware, device authentication, or backend confirmation.

`BLE_LICENSE=commercial` is the default. Use `BLE_LICENSE=nonprofit` only when the
project qualifies under the [FlutterBluePlus License](https://pub.dev/packages/flutter_blue_plus/license).
Selecting an enum value does not purchase or validate a license. Commercial use,
including development by a for-profit organization, requires a commercial license.
The dependency may send build-time license telemetry as described in its license.
Never put tokens, private keys, or passwords in `--dart-define`.

## Features

- BLE scanning with a 30-second timeout, service/manufacturer scan filters and live name/ID result search,
  deduplication, live RSSI, and explicit scan cancellation.
- Connection/disconnection, bounded retries, GATT discovery, queued reads/writes,
  writes with/without response, notifications/indications, unsubscribe, and MTU.
- One Connect flow with automatic OS pairing and optional required Android pairing;
  manual Pair device is under Advanced / Security.
- NFC tag metadata and automatic Android MIFARE Classic memory reads using the
  factory default key, with custom Key A/B available for protected sectors.
- NFC structured record inspection and Text/URL/JSON/Wi-Fi/vCard/raw HEX writing
  with capacity/read-only checks, session timeout, and cancellation.
- NFC-assisted discovery with firmware identity validation before registration.
- Device repository list/detail/rename/remove and protocol-backed configuration.
- Material 3 light/dark themes and loading, error, and empty states.
- Dio HTTPS/bearer/refresh primitives, Secure Storage, and optional MQTT TLS/QoS.

## Interface

The interface uses a shared cobalt/neutral theme with light and dark modes,
Overview/Devices/Settings bottom navigation, focused BLE/NFC scan panels, and
collapsible technical controls. The global development banner is removed;
backend and authentication outcomes still reflect the real integration state.

See the [light overview](docs/screenshots/overview-light.png) and
[dark overview](docs/screenshots/overview-dark.png) captured on an iPhone simulator.
The Bluetooth-unavailable status in those screenshots reflects simulator hardware.
Scanning motion runs only during an active session and respects reduced motion.

## Architecture

`lib/app` contains the composition root, router, theme, and lifecycle integration.
`lib/core` provides transport and networking services. `lib/features` separates
presentation, application, domain, and data responsibilities where needed.
`lib/shared/widgets` contains common UI.

`BleAdapter` isolates plugin access, with `FlutterBluePlusAdapter` as the production
implementation. App-owned discovery and connection models keep the scanner and
connection lifecycle testable. GATT uses `BluetoothService` and
`BluetoothCharacteristic`, preserving characteristic instance identifiers.

Riverpod manages dependencies, discovery state, adapter/connection streams, NFC
async state, repository queries, and theme. Some GATT interaction state remains
local to widgets. Backend data is the business source of truth; discovery state is
held only in memory.

## Format, verify, and build

GNU Make is an optional convenience layer over the Flutter/Dart CLI. Run `make`
or `make help` to list commands. The Makefile works with GNU Make 3.81 or newer.
On Windows, use a GNU Make environment or run the Flutter commands directly.

```bash
make deps
make run dev
make run prod
make run dev DEVICE=<device-id>
make format
make check
make build-apk dev
make build-ios-simulator prod
make integration-test dev DEVICE=<simulator-id>
```

Use `dev` for `development` or `prod` for `production` with `run`, `build-apk`,
`build-ios-simulator` and `integration-test`. Omitting the environment defaults to
production. Select only one environment per invocation. The legacy `APP_ENV`
option remains supported; conflicting selections fail before running Flutter.
`BLE_LICENSE` defaults to `commercial`.
Run and build targets pass both settings explicitly to Flutter. Select nonprofit
mode only when eligible. Use `FLUTTER` and `DART` to override executable paths.
Integration tests require an explicit `DEVICE`; `make devices` lists available IDs.
`make coverage` writes test coverage to `coverage/lcov.info`.

CI can run `make ci` to resolve dependencies with `--enforce-lockfile`, then check
formatting, analyze, and test in sequence. Formatting checks never modify files,
and failures stop the pipeline. Native build and integration-test targets remain
explicit so CI runners can select the appropriate Android SDK or macOS/Xcode
environment. The Makefile does not configure signing, deployment, or publishing.

The equivalent CLI commands remain available:

```bash
dart format .
flutter analyze
flutter test
flutter build apk --debug
flutter build ios --simulator
flutter test integration_test/navigation_test.dart -d <simulator-id>
```

The formatter uses an 80-column width and preserves intentional trailing commas
so widget trees and argument lists stay readable. Imports are grouped, fields use
separate declarations, and larger GATT handlers are separated from widget layout.

See [Android setup](docs/android-setup.md), [iOS setup](docs/ios-setup.md),
[testing guide](docs/testing-guide.md), and [verification report](docs/verification-report.md).

## Integration limits

A vendor `DeviceProtocol` is required for trusted identity, authentication,
configuration, firmware information, request correlation, and packet framing.
These mechanisms are not invented without firmware specifications. Onboarding
rejects registration when the protocol or backend is unavailable.

No official API endpoints, login flow, or MQTT topics are assumed. Raw NFC APDU,
UTF-16 Text, complete product state machines, and a
full set of custom scanning animations remain outside the current implementation.
Related workflows share screens rather than having 15 separate routes.

Passing mock tests or simulator builds does not prove BLE/NFC hardware works.
Validate on physical phones, peripherals, and NFC tags before production rollout.
See [BLE protocol](docs/ble-protocol.md), [NFC payload](docs/nfc-payload.md),
[onboarding](docs/device-onboarding.md), [backend integration](docs/backend-integration.md),
[security](docs/security.md), and [technology stack](docs/technology-stack.md).

The [reusable NFC core](docs/nfc-core.md) exposes structured records and generic
NDEF writes. Device JSON parsing and onboarding remain in the consuming feature.

[NFC Studio tools](docs/nfc-studio.md) include advanced tag/memory inspection,
HEX/ASCII/Decimal views, offline conversion and NDEF analysis, JSON/text dump
export, and Text/URL/JSON/Wi-Fi/vCard/raw HEX writers.
In NFC Data Tools, expand Export tag dump, select **File format** (JSON or Text),
then choose **Save file** to write the full scan through the native file dialog.
**Share file** opens the system share sheet. Cancelling a save does
not report success; no broad storage permission is needed.

Recognized Classic scans now expose **Memory structure → Open memory map**,
including metadata-only scans. The map shows physical block roles and read status,
with block details and HEX/ASCII/Decimal bytes when available.

Brand assets are in `assets/branding`; regenerate launcher icons with
`make brand-assets` (Flutter, macOS Swift, Python 3 and Pillow required). Android adaptive and
themed icons and every configured iOS AppIcon size use the original Material hub logo.

## QR Studio

Open **QR Studio** from Overview. Scan with the camera or enter raw content
manually. Inspect Text, HTTP(S) URLs, JSON, Wi-Fi and basic text vCards, retain raw
content and copy it. URLs are never opened automatically. QR Studio has no
BLE/NFC onboarding or writer handoff.

The Create tab builds Text, URL, JSON, Wi-Fi or vCard payloads, with a maximum of
2000 UTF-8 bytes. Generate the QR, then **Save PNG** through the native file dialog
or **Share PNG** through the native share sheet. Saving targets Files/Documents,
not automatic photo-library insertion. Wi-Fi credentials are encoded in plain
text; share only when intended. No history or backend is required.

`lib/core/services/qr/qr_payload.dart` is pure Dart and reusable without camera,
Flutter UI or a project-specific device schema. The camera and PNG exporter live
in `lib/features/qr_studio`. The scanner uses the bundled Android ML Kit model
(`mobile_scanner` 7.5.0), `qr_flutter` 4.1.0 renders codes, and `file_picker` saves
bytes through native dialogs. Existing `share_plus` handles sharing. Camera
permission is requested only after Scan is pressed; a physical phone is required
to verify camera recognition and native save/share destinations end to end.

## Automatic NFC memory inspection

Press **Read NFC** once. For supported Android MIFARE Classic tags, NodeLink reads
memory with factory Key A `FFFFFFFFFFFF`; there is no memory-mode switch.
NDEF records are retained when the same tag also exposes NDEF. A different key can
be chosen in Read options. If memory is incomplete, **Use custom key** brings the
key form into view. Only the selected key is tried; keys are not saved, searched
or inserted into returned block data. NDEF writing stays an explicit separate action.

**Tag memory** shows read totals, a compact previous/sector/next selector, the
selected sector's block grid and byte data. HEX colors distinguish manufacturer,
data, value blocks, Key A slots, access bits/GPB and Key B slots. Grid borders
separately show read status. A collapsed Color guide explains both systems.
Unread blocks keep their status instead of becoming zero-filled data.

## Shared selection controls

NFC, Tag Memory, Data Tools and QR forms use the controlled `AppSelect<T>` widget
in `lib/shared/widgets/app_select.dart`. Choices open in a bottom sheet capped at
60% of available height (maximum 440 logical pixels). Lists scroll internally;
8 or more choices enable local label search. Selection has a check mark and
highlight, disabled controls do not open, and dismissing keeps the current value.
The heading/search stay pinned while only the option list scrolls. When the
keyboard is visible, the sheet uses more of the available area with a compact
header on short screens. If even the pinned controls cannot fit, the keyboard
is dismissed without clearing the search. Searchable sheets retain their height
while filtering.
Existing segmented controls remain for navigation and theme modes.

BLE Discovery keeps **Search scanned devices** beside its results. Name/device-ID
search is case-insensitive, updates during scanning and remains available after
stopping; changing or clearing it never starts a new scan or discards discoveries.
Service UUID/manufacturer filters apply when starting a new scan.
NFC Data Tools has one **Load scanned data** action. Mixed scans select NDEF or
Classic memory through Data source; Classic additionally selects a read block.

To scan by a device-name prefix, open **Scan filters** and enter **Device name prefix** before starting a
BLE scan (for example `ESP_`). Matching uses a trimmed, case-insensitive
starts-with comparison; empty includes all names. Changing the prefix applies
to the next scan. This acquisition filter is separate from the live result
search, which can further narrow the retained matching devices by name or ID.

## BLE connection and pairing policy

Device details exposes one **Connect** action. The default Automatic policy
connects and discovers services, leaving pairing prompts to the OS when protected
GATT access requires them. It does not force every device to bond or mark a
connection as authenticated. **Advanced / Security / Pair device** remains an
Android diagnostic action and is enabled only while connected.

Projects requiring explicit Android pairing can override the per-device policy:

```dart
blePairingPolicyProvider.overrideWith(
  (ref, deviceId) => BlePairingPolicy.required,
)
```

Required setup runs connect, native bond, then service discovery. Pairing
rejection/failure stops setup and disconnects; it is not automatically retried.
iOS projects keep Automatic: their firmware/protocol must require protected GATT
access to trigger OS-managed pairing. Unsupported explicit pairing fails clearly
rather than claiming security. Passkey entry and confirmation use system dialogs;
there is no app-level PIN form or hardcoded PIN.

`BleService.connectAndDiscover` reports connecting/pairing/discovering stages.
Cancellation and native disconnect checks prevent late setup results from being
reported as ready; an older setup cannot disconnect a newer session for the same
transport ID. Bonding still does not authenticate project-specific device identity.

## Read-only NFC tag comparison

Open **NFC Studio → Compare tags**. The latest read can initialize Source; use
**Read source** and **Read target** to capture each tag separately. Read options
accept the factory default or one known Key A/Key B, cleared after each attempt.
Replacing a snapshot clears it first; cancelling never restores stale data.

The report compares reported family, UID/length, protocols, ATQA/SAK, geometry,
NDEF access and validated Classic memory coverage. Select a sector and expand a
block to inspect source/target HEX with changed bytes highlighted. Missing or
malformed blocks remain unknown. Trailer key slots are excluded from equality
because returned bytes do not prove recovered keys. Raw memory comparisons
require matching Classic geometry, including 4K upper-sector addressing.

This is a read-only diagnostic: matching structure or bytes does not establish
acceptance by an access reader, CUID/Gen2 status or writable UID capability.
Physical phone/tag verification remains necessary.

## NFC scan history and dump import

Open **NFC Studio → Scan history** after reading a tag, then **Save scan** to
persist a named snapshot with optional notes. Saves are explicit. Search by name,
notes, UID or origin; edit metadata or delete an entry from the list. Saved data
survives app restart in application-private storage (up to 50 entries / 8 MiB).
Raw dump bytes may contain sensitive information; save only data you want to keep.
Read authentication requests are never stored.

**Import dump** accepts NodeLink `nfc-dump` v1 JSON, complete Classic HEX text
(20 / 64 / 128 / 256 blocks), or MCT text with all 5 / 16 / 32 / 40 sector headers.
MCT unknown or partially masked blocks remain unread. Missing MCT sectors must
have headers and unknown block lines; ambiguous geometry is rejected. Use JSON
exports for a full NodeLink snapshot round trip; the descriptive Text export is
not an import format. Maximum import size is 512 KiB.

Every entry shows **Scan** or **Imported** and its timestamp. Open an entry to
inspect its Memory Map, records and Data Tools without the physical tag. Imported
capabilities remain unverified file metadata. In **Compare tags**, use **Load
saved source** / **Load saved target** to choose history entries or import a file.
No NFC session starts when loading saved data; comparison still excludes trailer
key slots and does not establish access-reader acceptance.
