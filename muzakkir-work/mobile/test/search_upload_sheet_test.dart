import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:digital_memory_assistant/providers/api_providers.dart';
import 'package:digital_memory_assistant/screens/search_screen.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _DelayedUploadAdapter implements HttpClientAdapter {
  _DelayedUploadAdapter(this._completer);

  final Completer<ResponseBody> _completer;
  int requestCount = 0;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requestCount++;
    return _completer.future;
  }
}

void main() {
  testWidgets(
      'SearchScreen disables upload while in-flight and clears file + state on Done',
      (tester) async {
    final completer = Completer<ResponseBody>();
    final adapter = _DelayedUploadAdapter(completer);
    final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8000'))
      ..httpClientAdapter = adapter;

    var viewedMemories = false;
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dioProvider.overrideWithValue(dio),
          memoriesListProvider.overrideWith((ref) async => const []),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              home: SearchScreen(
                onViewMemories: () => viewedMemories = true,
                pickFileOverride: () async => PlatformFile(
                  name: 'study_notes.txt',
                  size: 12,
                  bytes: Uint8List.fromList('banker notes'.codeUnits),
                ),
              ),
            );
          },
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Pick file
    await tester.tap(find.text('Browse'));
    await tester.pumpAndSettle();
    expect(find.text('study_notes.txt'), findsOneWidget);

    // Start upload
    await tester.tap(find.text('Upload to Memory'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Sheet is open, upload is loading, and only 1 request was sent
    expect(find.text('Uploading...'), findsOneWidget);
    expect(find.text('Uploading, extracting text & embedding into pgvector…'),
        findsOneWidget);
    expect(adapter.requestCount, 1);

    // Complete upload response
    completer.complete(
      ResponseBody.fromString(
        jsonEncode({
          'id': '12345678-1234-1234-1234-1234567890ab',
          'original_filename': 'study_notes.txt',
          'status': 'processed',
        }),
        201,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Stored in vector memory'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    // Dismiss via Done -> clears selected file and resets upload state
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(viewedMemories, isTrue);
    expect(find.text('No document selected'), findsOneWidget);
    expect(container.read(uploadControllerProvider).value, isNull);
  });
}
