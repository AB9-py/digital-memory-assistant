import 'package:digital_memory_assistant/models/health_status.dart';
import 'package:digital_memory_assistant/providers/api_providers.dart';
import 'package:digital_memory_assistant/screens/health_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('validateServerUrl', () {
    test('rejects empty or whitespace-only URL', () {
      expect(validateServerUrl(''), isNotNull);
      expect(validateServerUrl('   '), isNotNull);
    });

    test('rejects non-http/https schemes and missing host', () {
      expect(validateServerUrl('ftp://127.0.0.1:8000'), isNotNull);
      expect(validateServerUrl('127.0.0.1:8000'), isNotNull);
      expect(validateServerUrl('http://'), isNotNull);
    });

    test('accepts valid http and https URLs', () {
      expect(validateServerUrl('http://127.0.0.1:8000'), isNull);
      expect(validateServerUrl('https://api.example.com/'), isNull);
      expect(validateServerUrl('  http://192.168.1.10:8000  '), isNull);
    });
  });

  testWidgets('ConfigureServerDialog validates URL, saves valid URL, and disposes cleanly',
      (tester) async {
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          healthProvider.overrideWith(
            (ref) async => const HealthStatus(
              status: 'ok',
              database: 'connected',
              version: '0.1.0',
              environment: 'development',
              latencyMs: 10,
            ),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const MaterialApp(home: HealthScreen());
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open server configuration dialog
    await tester.tap(find.byTooltip('Configure Backend URL'));
    await tester.pumpAndSettle();
    expect(find.text('Configure Backend Server'), findsOneWidget);

    // Invalid URL keeps dialog open and displays validation error
    await tester.enterText(find.byType(TextField), 'not-a-url');
    await tester.tap(find.text('Save & Reconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Configure Backend Server'), findsOneWidget);
    expect(
      find.text('Enter a valid http:// or https:// URL (e.g. http://127.0.0.1:8000).'),
      findsOneWidget,
    );

    // Enter valid URL with trailing slash and save
    await tester.enterText(find.byType(TextField), 'http://192.168.1.50:8000/');
    await tester.tap(find.text('Save & Reconnect'));
    await tester.pumpAndSettle();

    expect(find.text('Configure Backend Server'), findsNothing);
    expect(container.read(apiBaseUrlProvider), 'http://192.168.1.50:8000');
  });
}
