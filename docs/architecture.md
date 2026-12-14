# Architecture

The application uses feature-first organization with presentation, application,
domain, and data layers according to each feature's complexity.

- `app/providers.dart`: Riverpod composition root, environment selection, and scan state.
- `app/app.dart`: application identity, GoRouter, Material themes, and lifecycle.
- `core/services/ble`: plugin adapter, app-owned transport models, and BLE service.
- `core/services/nfc`: reusable native sessions, tag metadata/capabilities, immutable
  NDEF records with independent decoding outcomes, generic writes and optional
  known-key Classic memory reads. Public entry point: `nfc.dart`.
- `features/nfc_scanning`: nodelink JSON validation, identity selection and UI.
- `core/services/mqtt`: optional TLS transport independent of BLE/NFC.
- `core/networking`: HTTPS client and secure credential primitives.
- `features/device_onboarding`: firmware identity contract and registration orchestration.
- `features/ble_pairing/presentation/widgets`: GATT layout separated from action handlers.

`BleAdapter` is the injectable transport boundary. `FlutterBluePlusAdapter` handles
real scanning, connection streams, discovery, characteristic operations, notification
enablement/cleanup, Android bonding, and platform-aware MTU access.
`BleService` adds command ordering, timeouts, retries, and disposal safeguards.

The UI uses app-owned `BleDevice` and `BleConnectionUpdate` discovery/connection
models. GATT keeps the plugin's actual `BluetoothCharacteristic` objects so repeated
UUIDs retain their instance identifiers.

Riverpod holds scan and NFC async state, stream dependencies, theme, and repository
queries. No business database or persistent cache exists. Secure Storage is reserved
for credentials. Production repositories fail until configured; development data
is explicitly labeled and disappears on restart.

Discovery identifiers are transport addresses, not business identity. NFC hints
are carried to onboarding and compared with identity returned by the firmware.
Moving the app to the background cancels scan/NFC work and disposes BLE connections.
Background BLE modes are not enabled. MQTT is never a prerequisite for BLE/NFC.

The NFC core never imports application features or interprets device schemas.
Unsupported/malformed NDEF records retain their raw bytes and do not fail the
entire read. The feature builds JSON writes and parses individual records; multiple
identity candidates do not automatically trigger onboarding. See [NFC core](nfc-core.md)
for the API, migration notes and project reuse examples.

NFC byte conversion, NDEF wire parsing/encoding, standard record factories and
dump serialization live in core. The feature owns forms, format-specific UI,
memory presentation, offline tools and explicit OS file sharing. The share plugin
is confined to `features/nfc_scanning/data/nfc_dump_exporter.dart`.
