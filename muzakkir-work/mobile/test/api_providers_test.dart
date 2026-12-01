import 'dart:convert';
import 'dart:typed_data';

import 'package:digital_memory_assistant/providers/api_providers.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }
}

Dio _buildMockDio(_MockAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'));
  dio.httpClientAdapter = adapter;
  return dio;
}

Map<String, List<String>> get _jsonHeaders => const {
      Headers.contentTypeHeader: ['application/json'],
    };

void main() {
  group('Provider unit tests with mocked Dio', () {
    test('apiBaseUrlProvider updates dioProvider baseUrl', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(dioProvider).options.baseUrl, 'http://127.0.0.1:8000');
      container.read(apiBaseUrlProvider.notifier).state = 'http://10.0.2.2:8000';
      expect(container.read(dioProvider).options.baseUrl, 'http://10.0.2.2:8000');
    });

    test('searchControllerProvider executes search, handles blank query, and handles error',
        () async {
      var shouldFail = false;
      final adapter = _MockAdapter((options) async {
        expect(options.path, '/api/v1/memories/search');
        if (shouldFail) {
          return ResponseBody.fromString(
            jsonEncode({'detail': 'Database unavailable'}),
            503,
            headers: _jsonHeaders,
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'query': "What is Banker's algorithm?",
            'total_results': 1,
            'results': [
              {
                'chunk_id': 'c-1',
                'memory_id': 'm-1',
                'original_filename': 'OS_Notes.pdf',
                'content': "Banker's algorithm tests for safe states.",
                'page_number': 5,
                'chunk_index': 0,
                'similarity_score': 0.87,
              },
            ],
          }),
          200,
          headers: _jsonHeaders,
        );
      });

      final container = ProviderContainer(
        overrides: [dioProvider.overrideWithValue(_buildMockDio(adapter))],
      );
      addTearDown(container.dispose);

      // Whitespace-only query resets to null without issuing HTTP request
      await container.read(searchControllerProvider.notifier).search(query: '   ');
      expect(adapter.requests, isEmpty);
      expect(container.read(searchControllerProvider).value, isNull);

      // Valid query parses SearchResponse
      await container
          .read(searchControllerProvider.notifier)
          .search(query: "What is Banker's algorithm?");
      expect(adapter.requests.length, 1);
      final res = container.read(searchControllerProvider).value;
      expect(res, isNotNull);
      expect(res!.totalResults, 1);
      expect(res.results.single.originalFilename, 'OS_Notes.pdf');

      // Error transitions AsyncValue to AsyncError
      shouldFail = true;
      await container.read(searchControllerProvider.notifier).search(query: 'deadlock');
      expect(container.read(searchControllerProvider).hasError, isTrue);
    });

    test('uploadControllerProvider posts multipart file and handles null body safely',
        () async {
      var returnEmptyBody = false;
      final adapter = _MockAdapter((options) async {
        if (options.path == '/api/v1/memories/upload') {
          expect(options.queryParameters['user_id'], demoUserId);
          if (returnEmptyBody) {
            return ResponseBody.fromString('', 201);
          }
          return ResponseBody.fromString(
            jsonEncode({
              'id': 'mem-123',
              'original_filename': 'notes.txt',
              'status': 'processed',
            }),
            201,
            headers: _jsonHeaders,
          );
        }
        return ResponseBody.fromString(
          jsonEncode({'total': 0, 'items': []}),
          200,
          headers: _jsonHeaders,
        );
      });

      final container = ProviderContainer(
        overrides: [dioProvider.overrideWithValue(_buildMockDio(adapter))],
      );
      addTearDown(container.dispose);

      final file = PlatformFile(
        name: 'notes.txt',
        size: 5,
        bytes: Uint8List.fromList('hello'.codeUnits),
      );

      await container.read(uploadControllerProvider.notifier).upload(file: file);
      final result = container.read(uploadControllerProvider).value;
      expect(result, isNotNull);
      expect(result!.memoryId, 'mem-123');
      expect(result.filename, 'notes.txt');
      expect(result.status, 'processed');

      // Null/empty JSON body yields AsyncError instead of null-check crash
      returnEmptyBody = true;
      await container.read(uploadControllerProvider.notifier).upload(file: file);
      final uploadState = container.read(uploadControllerProvider);
      expect(uploadState.hasError, isTrue);
      expect(uploadState.error, isA<FormatException>());
    });

    test('memoriesListProvider and performDeleteMemory handle success and failures',
        () async {
      final adapter = _MockAdapter((options) async {
        if (options.method == 'GET' && options.path == '/api/v1/memories') {
          return ResponseBody.fromString(
            jsonEncode({
              'total': 1,
              'items': [
                {
                  'id': 'mem-1',
                  'user_id': demoUserId,
                  'original_filename': 'syllabus.pdf',
                  'file_type': 'PDF',
                  'file_path': '/uploads/syllabus.pdf',
                  'file_size_bytes': 2048,
                  'status': 'processed',
                  'created_at': '2026-11-01T10:00:00Z',
                  'updated_at': '2026-11-01T10:00:00Z',
                },
              ],
            }),
            200,
            headers: _jsonHeaders,
          );
        }
        if (options.method == 'DELETE' && options.path == '/api/v1/memories/mem-1') {
          return ResponseBody.fromString(
            jsonEncode({'deleted': true}),
            200,
            headers: _jsonHeaders,
          );
        }
        return ResponseBody.fromString(
          jsonEncode({'detail': 'Not found'}),
          404,
          headers: _jsonHeaders,
        );
      });

      final dio = _buildMockDio(adapter);
      final container = ProviderContainer(
        overrides: [dioProvider.overrideWithValue(dio)],
      );
      addTearDown(container.dispose);

      final items = await container.read(memoriesListProvider.future);
      expect(items.length, 1);
      expect(items.single.originalFilename, 'syllabus.pdf');

      final okDelete = await performDeleteMemory(dio, 'mem-1');
      expect(okDelete.success, isTrue);
      expect(okDelete.errorMessage, isNull);

      final failDelete = await performDeleteMemory(dio, 'missing-id');
      expect(failDelete.success, isFalse);
      expect(failDelete.errorMessage, 'Not found (HTTP 404)');
    });
  });
}
