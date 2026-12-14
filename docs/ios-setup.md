# iOS setup

The display name and bundle name are `NodeLink`. The example bundle identifier
is `com.example.nodelink`, with `.RunnerTests` for the test target.
Deployment target is iOS 15.0.

Info.plist contains English Bluetooth/NFC usage descriptions. Runner.entitlements
contains the NFC `TAG` reader-session format and is referenced by Xcode build
settings. Add vendor ISO7816 application identifiers only when the actual protocol
requires them; no fictional AID is configured.

For a physical iPhone, select your team and bundle identifier, enable Near Field
Communication Tag Reading, and provision a matching profile. The changed bundle
identifier represents a separate installation; credentials are not migrated.

```bash
flutter build ios --simulator
flutter run -d <iphone-id> --dart-define=BLE_LICENSE=commercial
```

`flutter_blue_plus` uses CoreBluetooth. Pairing is OS-managed and iOS does not expose
Android-style explicit bonding or BLE MAC addresses. MTU is negotiated by the OS;
the app reads the negotiated value rather than invoking Android's request API.
SPM permission_handler uses the usage-description keys to enable permissions.

Background BLE is not enabled. BLE/NFC sessions are ended when the app goes into
the background. A simulator build checks compilation only; real BLE/NFC acceptance
requires a physical iPhone, peripheral, and NFC tags.

QR Studio supplies `NSCameraUsageDescription` and requests camera permission only
when Scan is pressed. PNG saving uses the native file export dialog; photo-library
permissions are not needed. Sharing provides an anchor for iPad popovers.
