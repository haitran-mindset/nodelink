# Backend and MQTT integration

No official API specification is provided, so no production endpoint is assumed.
Override `repositoryProvider` with a `DeviceRepository` backed by the agreed API.
Backend data is the business source of truth; validate list/register/rename/remove
responses against that contract. Do not use the development repository in production.

`ApiClient` requires HTTPS, sets connection/send/receive timeouts, obtains bearer
tokens from Secure Storage, and rejects cross-origin authenticated requests.
Dio exposes request cancellation through `CancelToken` at call sites.

The integration supplies `RefreshCredentials`, using a separate client to avoid
recursive refresh interception. Refresh is single-flight and each request is retried
at most once. Do not retry a non-idempotent operation without a backend idempotency
contract. Login/logout UI, API error/response schemas, and refresh endpoints remain
integration work. Dispose the API client when its provider or scope ends.

`CredentialStore` persists access/refresh tokens only. Never log credentials or
supply them through source files or dart-define settings.

`MqttService` offers TLS using system trust, connection/message streams, bounded
connection retry/backoff (at most three attempts), subscribe/unsubscribe/publish,
and configurable QoS. Disconnect invalidates pending retries. Restore subscriptions
after reconnecting. JSON parsing requires an object and limits input to 64 KiB;
validate the application schema separately.

No broker, topic schema, or MQTT UI is assumed. MQTT is optional and is never a
prerequisite for local BLE/NFC workflows. Default `ENV=production` rejects missing
backend operations; `ENV=development` enables labeled in-memory business data.
