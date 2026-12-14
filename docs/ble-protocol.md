# BLE transport and firmware protocol

The BLE implementation uses `flutter_blue_plus` 2.3.16 through `BleAdapter`.
Scanning checks hardware/adapter availability and permissions, requests continuous
advertisement updates, filters service UUID/name/manufacturer bytes, deduplicates
transport IDs, and stops after 30 seconds or explicit cancellation.
Manufacturer bytes retain the company identifier in little-endian order before
its data. They are discovery hints only.

Connections have a 15-second native timeout and a 16-second service guard. Retry is
bounded to at most three attempts, with two attempts by default. Cancelling the
connection stream disconnects the native device; disposal also rejects pending
connection futures. Initial disconnected values from the plugin are ignored while
a new connection is being established.

GATT discovery/read/write use 10-second limits. Writes preserve the distinction
between response and no-response. A serial command queue survives failed commands.
The UI uses discovered characteristic objects rather than reconstructing them from
UUIDs, preserving primary-service and instance identifiers.

Notification listeners attach before CCCD enablement. Cancelling a subscription
removes its value listener and disables notifications while the device is connected.
The plugin chooses notifications/indications from characteristic capabilities.
Android can request MTU; iOS reports the MTU negotiated by CoreBluetooth.
Android bonding uses `BluetoothDevice.createBond`, which waits for the OS result.
Successful bonding still does not authenticate a device at the application level.
iOS pairing is handled by the OS when protected resources require it.

`BLE_LICENSE` selects the required plugin enum: `commercial` by default, or
`nonprofit` for qualifying use. This setting is not a substitute for obtaining a
commercial license. See the technology stack and security documentation.

Implement `DeviceProtocol.identify`, `authenticate`, and `configure`, then override
`deviceProtocolProvider`. The vendor must supply UUIDs, encoding, framing, packet
limits, request correlation, authentication, replay protection, identity trust
anchors, and configuration acknowledgement semantics. No official hardware
protocol, fragmentation, or request/response scheme is assumed.

A successful GATT write only confirms transport completion. After a command timeout,
disconnect/reconnect before retrying if the firmware could still process the old
command. The queue does not cancel a native operation already in flight.
