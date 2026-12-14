# Historical flutter_core implementation and migration plan

Current project/package/workspace: `nodelink`; display name: `NodeLink`. Native
application IDs now use `com.example.nodelink`. This plan records the earlier
FlutterCore migration.

## Constraints

Android/iOS, Riverpod in-memory state, no local database, and no persistent business
cache. BLE/NFC remain independent of networking. Firmware identity/authentication
requires a vendor protocol. Production backend endpoints are not invented.

## Current update

1. Rename the Dart package, application widget, Android label/application ID, iOS
   display/bundle names, test imports, and Platform Channel to `flutter_core`.
2. Replace the former BLE dependency with pinned `flutter_blue_plus` 2.3.16.
3. Introduce an injectable `BleAdapter` around static plugin APIs and preserve scan,
   connection, disposal, GATT, MTU, notification, and retry behavior.
4. Use plugin bonding on Android, preserving OS-managed pairing on iOS.
5. Translate UI labels, errors, native permission descriptions, tests, and project
   documentation to English.
6. Group imports, separate members and action handlers, extract GATT layout, and
   format with 80-column width and preserved trailing commas.
7. Update migration tests, run formatter/analyzer/tests, and build both platforms.
8. Record fresh verification evidence and remaining hardware/specification limits.

## Verification scope

Regression tests cover queued command failures, NFC payload/state transitions,
identity mismatch, missing backend, scan cancellation while awaiting readiness,
connection/discovery disposal, and adapter GATT/notification behavior.
Integration navigation tests use mocked adapter state and do not prove physical
radio operation. Physical-device validation remains a separate acceptance task.
