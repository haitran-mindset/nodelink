# Android setup

The app uses application ID/namespace `com.example.nodelink` and display name
`NodeLink`. Kotlin `MainActivity` is under `com/example/nodelink`.
Compile SDK is 37, JDK is 17, and remaining versions follow the project scaffold.
Use a private application ID and release signing configuration for distribution.
The scaffold's debug signing configuration is not production signing.

The manifest declares legacy Bluetooth permissions through API 30, fine location
through API 30, Bluetooth SCAN/CONNECT, NFC, and Internet. BLE and NFC hardware
features are optional so unsupported phones can still open the app.

`nodelink/platform.sdkVersion` supplies the Android API level. Runtime permission
selection requests location on Android <=30 and Bluetooth SCAN/CONNECT on >=31.
Older phones may also require Location services to be enabled for discovery.
SCAN uses `neverForLocation`; the app does not derive location from advertising.
Some beacon results may therefore be filtered by Android.

BLE discovery, connection, GATT, and bonding now use `flutter_blue_plus`.
The native Platform Channel only supplies API level; there is no duplicate custom
bonding implementation. Explicit bonding is Android-only and still requires
application-level authentication afterward.

```bash
flutter pub get
flutter run -d <android-device> --dart-define=BLE_LICENSE=commercial
flutter build apk --debug
```

The new application ID installs separately from the previous app identity. Existing
secure credentials are not migrated. Review the FlutterBluePlus license before
commercial distribution and retain required notices.

QR Studio declares CAMERA permission and optional camera/autofocus features.
`mobile_scanner` uses the bundled ML Kit model so first-run QR recognition works
offline. It requests runtime camera permission when the camera screen starts.
PNG saving uses the system document picker without broad storage permissions.
