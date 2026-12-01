import 'dart:convert';
import 'dart:typed_data';

import 'package:digital_memory_assistant/core/api_error.dart';
import 'package:digital_memory_assistant/providers/api_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _handler(options);
}

RequestOptions _req() => RequestOptions(path: '/api/v1/memories/upload');

void main() {
  group('formatApiError', () {
    test('extracts FastAPI string detail and status code on 422/413/404', () {
      final err = DioException(
        requestOptions: _req(),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: _req(),
          statusCode: 422,
          data: {'detail': 'Uploaded file is empty.'},
        ),
      );

      final message = formatApiError(err);
      expect(message, 'Uploaded file is empty. (HTTP 422)');
      expect(message, isNot(contains('DioException')));
    });

    test('extracts FastAPI validation list detail messages', () {
      final err = DioException(
        requestOptions: _req(),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: _req(),
          statusCode: 422,
          data: {
            'detail': [
              {'loc': ['query', 'user_id'], 'msg': 'Field required'},
            ],
          },
        ),
      );

      expect(formatApiError(err), 'Field required (HTTP 422)');
    });

    test('handles connection errors and timeouts without raw DioException text', () {
      for (final type in [
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
      ]) {
        final msg = formatApiError(
          DioException(requestOptions: _req(), type: type),
        );
        expect(msg, contains('timed out'));
        expect(msg, isNot(contains('DioException')));
      }

      final connMsg = formatApiError(
        DioException(
          requestOptions: _req(),
          type: DioExceptionType.connectionError,
          message: 'The XMLHttpRequest onError callback was called.',
        ),
      );
      expect(connMsg, contains('Could not reach the backend server'));
      expect(connMsg, isNot(contains('DioException')));
    });

    test('handles HTML and non-JSON 5xx bodies cleanly', () {
      final htmlErr = DioException(
        requestOptions: _req(),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: _req(),
          statusCode: 502,
          data: '<html><body><h1>502 Bad Gateway</h1></body></html>',
        ),
      );
      final htmlMsg = formatApiError(htmlErr);
      expect(htmlMsg, contains('HTTP 502'));
      expect(htmlMsg, isNot(contains('<html>')));

      final textErr = DioException(
        requestOptions: _req(),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: _req(),
          statusCode: 500,
          data: 'Internal Server Error',
        ),
      );
      expect(
        formatApiError(textErr),
        'Server error (HTTP 500): Internal Server Error',
      );
    });

    test('handles unknown DioException and null response safely', () {
      final unknownErr = DioException(
        requestOptions: _req(),
        type: DioExceptionType.unknown,
      );
      final unknownMsg = formatApiError(unknownErr);
      expect(unknownMsg, isNot(contains('DioException')));
      expect(unknownMsg, contains('Network error'));

      final nullRespErr = DioException(
        requestOptions: _req(),
        type: DioExceptionType.badResponse,
        response: null,
      );
      expect(formatApiError(nullRespErr), 'The server returned an invalid response.');
    });
  });

  group('performDeleteMemory', () {
    test('returns friendly error message when backend returns 404 detail', () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode({'detail': 'Memory document not found or access denied.'}),
          404,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final result = await performDeleteMemory(dio, 'mem-missing');
      expect(result.success, isFalse);
      expect(
        result.errorMessage,
        'Memory document not found or access denied. (HTTP 404)',
      );
    });
  });
}
