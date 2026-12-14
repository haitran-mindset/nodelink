import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

/// Converts technical exceptions into concise, user-facing messages.
String formatUserError(Object error) {
  if (error is FormatException) {
    final message = error.message.trim();
    return message.isNotEmpty ? message : 'Invalid data format.';
  }
  if (error is StateError) {
    final message = error.message.trim();
    return message.isNotEmpty ? message : 'Operation cannot be completed.';
  }
  if (error is ArgumentError) {
    final message = error.message?.toString().trim() ?? '';
    return message.isNotEmpty ? message : 'Invalid argument.';
  }
  if (error is TimeoutException) {
    final message = error.message?.trim() ?? '';
    return message.isNotEmpty ? message : 'The operation timed out. Try again.';
  }
  if (error is PlatformException) {
    final message = error.message?.trim() ?? '';
    return message.isNotEmpty ? message : 'A device error occurred. Try again.';
  }
  if (error is DioException) {
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.transformTimeout =>
        'The network request timed out. Try again.',
      DioExceptionType.connectionError =>
        'Unable to reach the server. Check your connection.',
      DioExceptionType.cancel => 'The request was cancelled.',
      DioExceptionType.badCertificate =>
        'Secure connection verification failed.',
      DioExceptionType.badResponse =>
        'Server returned an error (${error.response?.statusCode ?? 'unknown'}).',
      DioExceptionType.unknown =>
        error.error != null
            ? formatUserError(error.error!)
            : 'A network error occurred. Try again.',
    };
  }

  final raw = error.toString().trim();
  for (final prefix in const [
    'Bad state: ',
    'FormatException: ',
    'Invalid argument(s): ',
    'Exception: ',
  ]) {
    if (raw.startsWith(prefix)) {
      final stripped = raw.substring(prefix.length).trim();
      if (stripped.isNotEmpty) return stripped;
    }
  }
  return raw.isEmpty ? 'An unexpected error occurred.' : raw;
}
