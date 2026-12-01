import 'dart:async';

import 'package:digital_memory_assistant/models/memory_models.dart';
import 'package:digital_memory_assistant/providers/api_providers.dart';
import 'package:digital_memory_assistant/screens/memories_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('MemoriesScreen pull-to-refresh awaits reload and recovers cleanly on error',
      (tester) async {
    var callCount = 0;
    final completer = Completer<List<MemoryItem>>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memoriesListProvider.overrideWith((ref) async {
            callCount++;
            if (callCount == 1) {
              return [
                MemoryItem(
                  id: 'mem-1',
                  userId: demoUserId,
                  originalFilename: 'notes.pdf',
                  fileType: 'PDF',
                  filePath: '/uploads/notes.pdf',
                  fileSizeBytes: 1024,
                  status: 'processed',
                  createdAt: DateTime(2026, 11, 1),
                  updatedAt: DateTime(2026, 11, 1),
                ),
              ];
            }
            return completer.future;
          }),
        ],
        child: const MaterialApp(home: MemoriesScreen()),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('notes.pdf'), findsOneWidget);

    // Trigger pull-to-refresh gesture
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Reload has been invoked while future is pending
    expect(callCount, 2);

    // Fail the refresh and verify UI settles cleanly without a stuck spinner
    completer.completeError(Exception('Network offline'));
    await tester.pumpAndSettle();

    expect(find.text('Failed to fetch memories'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
