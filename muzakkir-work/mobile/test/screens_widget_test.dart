import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:digital_memory_assistant/models/health_status.dart';
import 'package:digital_memory_assistant/models/memory_models.dart';
import 'package:digital_memory_assistant/models/search_models.dart';
import 'package:digital_memory_assistant/providers/api_providers.dart';
import 'package:digital_memory_assistant/screens/health_screen.dart';
import 'package:digital_memory_assistant/screens/memories_screen.dart';
import 'package:digital_memory_assistant/screens/search_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSearchController extends SearchController {
  _FakeSearchController(this._initial);

  final FutureOr<SearchResponse?> _initial;

  @override
  FutureOr<SearchResponse?> build() => _initial;

  @override
  Future<void> search({
    required String query,
    String userId = demoUserId,
    int topK = 5,
    double minSimilarity = 0.2,
  }) async {}
}

class _RouteAdapter implements HttpClientAdapter {
  _RouteAdapter(this._handler);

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

void main() {
  group('HealthScreen widget tests', () {
    testWidgets('shows loading state while probing /health', (tester) async {
      final completer = Completer<HealthStatus>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [healthProvider.overrideWith((ref) => completer.future)],
          child: const MaterialApp(home: HealthScreen()),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Probing GET /health...'), findsOneWidget);
    });

    testWidgets('shows healthy state when backend and DB are connected',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            healthProvider.overrideWith(
              (ref) async => const HealthStatus(
                status: 'ok',
                database: 'connected',
                version: '0.1.0',
                environment: 'development',
                latencyMs: 12,
              ),
            ),
          ],
          child: const MaterialApp(home: HealthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backend & DB Connected'), findsOneWidget);
      expect(find.text('12ms'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
    });

    testWidgets('shows partial healthy state when DB is disconnected',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            healthProvider.overrideWith(
              (ref) async => const HealthStatus(
                status: 'ok',
                database: 'disconnected',
                version: '0.1.0',
                environment: 'development',
                latencyMs: 9,
              ),
            ),
          ],
          child: const MaterialApp(home: HealthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backend Connected (DB Disconnected)'), findsOneWidget);
      expect(find.text('Disconnected'), findsOneWidget);
    });

    testWidgets('shows friendly error state on DioException without raw text',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            healthProvider.overrideWith(
              (ref) async => throw DioException(
                requestOptions: RequestOptions(path: '/health'),
                type: DioExceptionType.connectionError,
                message: 'XMLHttpRequest onError callback',
              ),
            ),
          ],
          child: const MaterialApp(home: HealthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backend Disconnected'), findsOneWidget);
      expect(
        find.textContaining('Could not reach the backend server'),
        findsWidgets,
      );
      expect(find.textContaining('DioException'), findsNothing);
    });
  });

  group('SearchScreen widget tests', () {
    testWidgets('shows initial prompt state when no search has run',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchControllerProvider
                .overrideWith(() => _FakeSearchController(null)),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Enter a query above or click a suggestion chip to retrieve semantic memory chunks.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows loading state while querying pgvector', (tester) async {
      final completer = Completer<SearchResponse?>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchControllerProvider
                .overrideWith(() => _FakeSearchController(completer.future)),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pump();

      expect(
        find.text('Querying pgvector via cosine similarity...'),
        findsOneWidget,
      );
    });

    testWidgets('shows search results cards on success', (tester) async {
      const response = SearchResponse(
        query: "What is Banker's algorithm?",
        totalResults: 1,
        results: [
          ChunkSearchResult(
            chunkId: 'c1',
            memoryId: 'm1',
            originalFilename: 'OS_Deadlocks.pdf',
            content: 'Banker algorithm checks safe resource allocation.',
            chunkIndex: 0,
            pageNumber: 5,
            similarityScore: 0.42,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchControllerProvider
                .overrideWith(() => _FakeSearchController(response)),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 relevant chunk(s) found'), findsOneWidget);
      expect(find.text('OS_Deadlocks.pdf'), findsOneWidget);
      expect(find.text('Page 5'), findsOneWidget);
      expect(find.text('42% match'), findsOneWidget);
    });

    testWidgets('shows empty grounding message when 0 results return',
        (tester) async {
      const response = SearchResponse(
        query: 'chocolate cake',
        totalResults: 0,
        results: [],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchControllerProvider
                .overrideWith(() => _FakeSearchController(response)),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('No matching chunks returned above similarity threshold'),
        findsOneWidget,
      );
    });

    testWidgets('shows friendly error message on DioException without raw text',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchControllerProvider.overrideWith(
              () => _FakeSearchController(
                Future<SearchResponse?>.error(
                  DioException(
                    requestOptions: RequestOptions(path: '/api/v1/memories/search'),
                    type: DioExceptionType.receiveTimeout,
                  ),
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Request timed out'), findsOneWidget);
      expect(find.textContaining('DioException'), findsNothing);
    });
  });

  group('MemoriesScreen widget tests', () {
    testWidgets('shows loading indicator while fetching memories', (tester) async {
      final completer = Completer<List<MemoryItem>>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            memoriesListProvider.overrideWith((ref) => completer.future),
          ],
          child: const MaterialApp(home: MemoriesScreen()),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        find.text('Loading stored documents from backend…'),
        findsOneWidget,
      );
    });

    testWidgets('shows empty state and invokes navigation callback',
        (tester) async {
      var navigated = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            memoriesListProvider.overrideWith((ref) async => const []),
          ],
          child: MaterialApp(
            home: MemoriesScreen(onNavigateToSearch: () => navigated = true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Documents in Memory Yet'), findsOneWidget);
      await tester.tap(find.text('Go to Upload'));
      expect(navigated, isTrue);
    });

    testWidgets('shows friendly error state on DioException', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            memoriesListProvider.overrideWith(
              (ref) async => throw DioException(
                requestOptions: RequestOptions(path: '/api/v1/memories'),
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: RequestOptions(path: '/api/v1/memories'),
                  statusCode: 500,
                  data: {'detail': 'PostgreSQL connection refused'},
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: MemoriesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Failed to fetch memories'), findsOneWidget);
      expect(
        find.text('PostgreSQL connection refused (HTTP 500)'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('renders memory cards and surfaces delete failure reason in SnackBar',
        (tester) async {
      final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
        ..httpClientAdapter = _RouteAdapter((options) async {
          return ResponseBody.fromString(
            jsonEncode({'detail': 'Permission denied for delete'}),
            403,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dioProvider.overrideWithValue(dio),
            memoriesListProvider.overrideWith(
              (ref) async => [
                MemoryItem(
                  id: '11111111-2222-3333-4444-555555555555',
                  userId: demoUserId,
                  originalFilename: 'CN_Routing.pdf',
                  fileType: 'PDF',
                  filePath: '/uploads/cn.pdf',
                  fileSizeBytes: 4096,
                  status: 'processed',
                  createdAt: DateTime(2026, 11, 2),
                  updatedAt: DateTime(2026, 11, 2),
                ),
              ],
            ),
          ],
          child: const MaterialApp(home: MemoriesScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CN_Routing.pdf'), findsOneWidget);
      expect(find.text('PROCESSED'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete document'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Document Memory'), findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Could not delete "CN_Routing.pdf": Permission denied for delete (HTTP 403)',
        ),
        findsOneWidget,
      );
    });
  });
}
