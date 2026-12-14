import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class CredentialStore {
  const CredentialStore(this.storage);

  final FlutterSecureStorage storage;

  Future<String?> accessToken() => storage.read(key: 'access_token');
  Future<void> save(String access, String refresh) async {
    await storage.write(key: 'refresh_token', value: refresh);
    await storage.write(key: 'access_token', value: access);
  }

  Future<void> clear() async {
    await storage.delete(key: 'access_token');
    await storage.delete(key: 'refresh_token');
  }
}

/// Refresh endpoint semantics must be supplied by the backend integration.
typedef RefreshCredentials = Future<void> Function();

class ApiClient {
  ApiClient(
    Uri base,
    CredentialStore credentials, {
    RefreshCredentials? refresh,
  }) {
    if (base.scheme != 'https' ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      throw ArgumentError(
        'Backend must use HTTPS without embedded credentials',
      );
    }
    dio = Dio(
      BaseOptions(
        baseUrl: base.toString(),
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 20),
      ),
    );
    dio.interceptors.add(
      QueuedInterceptorsWrapper(
        onRequest: (options, handler) async {
          try {
            final target = options.uri;
            if (target.scheme != base.scheme ||
                target.host != base.host ||
                target.port != base.port) {
              throw StateError('Cross-origin authenticated request rejected');
            }
            final token = await credentials.accessToken();
            if (token != null) {
              options.headers['Authorization'] = 'Bearer $token';
            }
            handler.next(options);
          } catch (error) {
            handler.reject(DioException(requestOptions: options, error: error));
          }
        },
        onError: (error, handler) async {
          if (error.response?.statusCode != 401 ||
              refresh == null ||
              error.requestOptions.extra['retried'] == true) {
            handler.next(error);
            return;
          }
          try {
            final failedHeader =
                error.requestOptions.headers['Authorization'] as String?;
            final latestToken = await credentials.accessToken();
            final latestHeader = latestToken == null
                ? null
                : 'Bearer $latestToken';
            // If an earlier queued 401 already refreshed the token, reuse it
            // instead of invoking refresh() again.
            if (latestHeader == null || latestHeader == failedHeader) {
              await refresh();
            }
            final request = error.requestOptions;
            request.extra['retried'] = true;
            request.headers.remove('Authorization');
            handler.resolve(await dio.fetch<dynamic>(request));
          } catch (_) {
            await credentials.clear();
            handler.next(error);
          }
        },
      ),
    );
  }

  late final Dio dio;
  void dispose() => dio.close(force: true);
}
