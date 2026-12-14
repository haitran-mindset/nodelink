# Device onboarding

BLE workflow: scanner, permissions, discovery, selection, connection, GATT discovery,
firmware identity/authentication, then repository registration.

NFC workflow: read and validate the payload, scan its service UUID, select a
candidate, connect, compare firmware identity with the NFC hint, authenticate, and
register. A shared service UUID cannot uniquely identify a device.

`Onboarding.register` rejects device ID, type, serial number, or service mismatches.
It calls the repository only after authentication succeeds. Configuration also
requires a configured firmware protocol and successful authentication.

No vendor `DeviceProtocol` is included. The UI explains the missing integration
rather than claiming successful authentication. Implement the vendor contract and
override the provider before physical onboarding can complete.

Development registration is explicitly in-memory and never backend confirmation.
The default production repository rejects operations until an API-backed repository
is configured. Transport connection, OS pairing/bonding, application authentication,
and backend registration are separate outcomes.
