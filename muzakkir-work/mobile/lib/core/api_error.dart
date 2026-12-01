import 'package:dio/dio.dart';

/// Converts [DioException] and other client/API errors into concise,
/// user-friendly messages. Never exposes raw `DioException [...]` text.
String formatApiError(Object error) {
  if (error is DioException) {
    return _formatDioException(error);
  }
  if (error is FormatException) {
    return error.message.isNotEmpty
        ? error.message
        : 'Received an invalid response from the server.';
  }
  if (error is ArgumentError) {
    final msg = error.message?.toString() ?? '';
    return msg.isNotEmpty ? msg : 'Invalid input provided.';
  }
  if (error is StateError) {
    return error.message;
  }

  final raw = error.toString().trim();
  if (raw.startsWith('Exception: ')) {
    return raw.substring('Exception: '.length).trim();
  }
  if (raw.contains('DioException')) {
    return 'A network error occurred while communicating with the server.';
  }
  return raw.isNotEmpty ? raw : 'An unexpected error occurred.';
}

String _formatDioException(DioException error) {
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return 'Request timed out. Make sure the backend server is responsive and try again.';
    case DioExceptionType.connectionError:
      return 'Could not reach the backend server. Check that FastAPI is running and the URL is correct.';
    case DioExceptionType.cancel:
      return 'The request was cancelled.';
    case DioExceptionType.badCertificate:
      return 'Secure connection failed due to an invalid server certificate.';
    case DioExceptionType.badResponse:
      return _formatBadResponse(error.response);
    case DioExceptionType.unknown:
      return 'Network error: unable to communicate with the backend server.';
  }
}

String _formatBadResponse(Response<dynamic>? response) {
  final statusCode = response?.statusCode;
  final data = response?.data;

  final detail = _extractFastApiDetail(data);
  if (detail != null) {
    return statusCode != null ? '$detail (HTTP $statusCode)' : detail;
  }

  if (data is String) {
    final trimmed = data.trim();
    final lower = trimmed.toLowerCase();
    final looksLikeHtml =
        lower.startsWith('<!doctype') || lower.startsWith('<html');
    if (trimmed.isNotEmpty && !looksLikeHtml && trimmed.length <= 200) {
      return statusCode != null
          ? 'Server error (HTTP $statusCode): $trimmed'
          : trimmed;
    }
  }

  if (statusCode == null) {
    return 'The server returned an invalid response.';
  }
  if (statusCode == 404) {
    return 'Requested resource was not found (HTTP 404).';
  }
  if (statusCode == 413) {
    return 'Uploaded file exceeds the maximum allowed size (HTTP 413).';
  }
  if (statusCode == 422) {
    return 'The server could not process this request or file (HTTP 422).';
  }
  if (statusCode >= 500) {
    return 'Backend server error (HTTP $statusCode). Check server logs and PostgreSQL connection.';
  }
  if (statusCode >= 400) {
    return 'Request rejected by the server (HTTP $statusCode).';
  }
  return 'Unexpected server response (HTTP $statusCode).';
}

String? _extractFastApiDetail(dynamic data) {
  if (data is! Map) {
    return null;
  }
  final detail = data['detail'];
  if (detail is String) {
    final trimmed = detail.trim();
    return trimmed.isNotEmpty ? trimmed : null;
  }
  if (detail is List && detail.isNotEmpty) {
    final messages = <String>[];
    for (final item in detail) {
      if (item is Map && item['msg'] is String) {
        final msg = (item['msg'] as String).trim();
        if (msg.isNotEmpty) {
          messages.add(msg);
        }
      }
    }
    if (messages.isNotEmpty) {
      return messages.join('; ');
    }
  }
  return null;
}
