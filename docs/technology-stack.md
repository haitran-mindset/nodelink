# Technology stack

Verified SDK: Flutter 3.47.1 stable, Dart 3.13.1, Xcode 27.2.
`pubspec.lock` records resolved dependency versions. The BLE package is pinned to
2.3.16 to avoid accidental API changes during this migration.

| Package | Direct version | License |
|---|---|---|
| flutter_blue_plus | 2.3.16 | FlutterBluePlus License |
| nfc_manager | 4.4.0 | MIT |
| nfc_manager_ndef | 1.1.0 | MIT |
| ndef_record | 1.4.2 | MIT |
| share_plus | 13.3.1 | BSD-3-Clause |
| cross_file | 0.3.5+5 | BSD-3-Clause |
| flutter_riverpod | 3.5.0 | MIT |
| go_router | 18.1.5 | BSD-3-Clause |
| permission_handler | 13.0.2 | MIT |
| dio | 5.11.1 | MIT |
| mqtt_client | 10.14.0 | MIT |
| flutter_secure_storage | 11.2.0 | BSD-3-Clause |
| cryptography | 2.9.0 | Apache-2.0 |

The previous BLE plugin and its transitive implementation packages have been
removed from the dependency graph. All BLE operations now use FlutterBluePlus
through an injectable adapter. Test doubles implement that adapter contract.

The [FlutterBluePlus License](https://pub.dev/packages/flutter_blue_plus/license)
requires a commercial license for use by for-profit organizations, including
development and testing. Qualifying nonprofit/educational use is exempt under
its terms. Set `BLE_LICENSE=commercial` (default) or `BLE_LICENSE=nonprofit` to
select the connection API enum. Selection does not establish license ownership.
The license also describes possible build-time telemetry containing package/app
metadata; it excludes source code and end-user data.

Direct dependency licenses were inspected; this is not a legal audit of every
transitive dependency. Preserve required copyright and license notices when
preparing a release. Cryptography is reserved for a vendor-defined authentication
protocol and is not currently used to invent a security mechanism.

`share_plus` and `cross_file` provide user-triggered NFC dump file handoff through
the OS share sheet. They are confined to the NFC feature and do not add network
requests or database storage to the reusable core.
