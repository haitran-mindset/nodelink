# Security

No local database, persistent business cache, embedded secret, or token logging is
used. Secure Storage is reserved for credentials; backend/MQTT transports use
HTTPS/TLS with normal certificate validation.

Firmware-provided device identity must be authenticated by the vendor protocol.
BLE transport addresses and NFC metadata are untrusted discovery hints. Registration
is rejected until firmware authentication is configured; no successful authentication
is simulated by default.

nodelink device NFC payload validation bounds size, version, fields, and UUID
syntax. Generic NDEF writers validate their representation without applying a
device schema. GATT writes
reject values outside 0..255. MQTT JSON is bounded and must be an object. The GATT
explorer can affect a peripheral directly; users must understand its protocol.

The cryptography dependency is reserved for future vendor integration. No custom
algorithm, private key, trust anchor, or fabricated security mechanism is introduced.
The vendor must define provisioning, key rotation, replay protection, and trust.

FlutterBluePlus requires an explicit license mode when connecting. The app defaults
to the commercial enum; this does not acquire a commercial license. Use nonprofit
mode only when eligible. The package license describes possible build-time metadata
telemetry, which does not include application source or end-user data.

Changing application/bundle identifiers creates a new app identity. Secure-storage
credentials are not automatically migrated. Configure identifiers, signing, backend
response validation, dependency notices, and vendor authentication before release.
No hardware security assessment has been performed.

## MIFARE Classic read mode

Only the key explicitly supplied by the user is tried. There is no dictionary,
brute-force, UID rewrite, sector-trailer write, or automatic format in this mode.
The key is kept in memory for one scan, excluded from scan results, and cleared
from mutable buffers and the input field afterward. Keys and dumps are never logged
or automatically transmitted. A read dump remains in memory until the user
explicitly exports a JSON/text file through the system share sheet. That handoff
creates a temporary cached file, and the user selects its destination. Dumps may
contain sensitive tag data; input authentication keys are not included.
A CUID can have a mutable UID; UID equality never establishes device authentication.

Wi-Fi NDEF records intentionally contain readable credentials. Password input and
preview are cleared after an attempted write or format change; credentials are
not logged. No automatic Wi-Fi connection, contact import or URL opening occurs.
Offline parsers bound input size and reject malformed/chunked NDEF wire messages.
