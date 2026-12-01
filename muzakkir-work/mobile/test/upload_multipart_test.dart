import 'dart:async';
import 'dart:typed_data';

import 'package:digital_memory_assistant/providers/api_providers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';

class _WebThrowingPathFile extends PlatformFile {
  _WebThrowingPathFile({
    required super.name,
    required super.size,
    super.bytes,
  });

  @override
  String? get path => throw StateError(
        'On web `path` is unavailable and accessing it causes this exception.',
      );
}

void main() {
  group('buildUploadMultipartFile regression tests', () {
    test('uses bytes without accessing path (bytes only, no path)', () async {
      final file = _WebThrowingPathFile(
        name: 'notes.txt',
        size: 11,
        bytes: Uint8List.fromList('hello world'.codeUnits),
      );

      final multipart = await buildUploadMultipartFile(file, isWeb: true);
      expect(multipart.filename, 'notes.txt');
      expect(multipart.length, 11);
    });

    test('prefers bytes on non-web too when bytes are populated', () async {
      final file = _WebThrowingPathFile(
        name: 'lecture.pdf',
        size: 4,
        bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
      );

      final multipart = await buildUploadMultipartFile(file, isWeb: false);
      expect(multipart.filename, 'lecture.pdf');
      expect(multipart.length, 4);
    });

    test('uses readStream fallback on non-web when bytes and path are null', () async {
      final file = PlatformFile(
        name: 'streamed.txt',
        size: 5,
        readStream: Stream.value([1, 2, 3, 4, 5]),
      );

      final multipart = await buildUploadMultipartFile(file, isWeb: false);
      expect(multipart.filename, 'streamed.txt');
      expect(multipart.length, 5);
    });

    test('throws StateError on web when bytes are missing without touching path', () async {
      final file = _WebThrowingPathFile(
        name: 'missing.pdf',
        size: 100,
        bytes: null,
      );

      await expectLater(
        () => buildUploadMultipartFile(file, isWeb: true),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Could not read bytes'),
          ),
        ),
      );
    });

    test('throws ArgumentError when selected bytes are empty', () async {
      final file = PlatformFile(
        name: 'empty.txt',
        size: 0,
        bytes: Uint8List(0),
      );

      await expectLater(
        () => buildUploadMultipartFile(file, isWeb: true),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('throws StateError when no bytes, path, or stream exist on non-web', () async {
      final file = PlatformFile(
        name: 'unreadable.pdf',
        size: 10,
      );

      await expectLater(
        () => buildUploadMultipartFile(file, isWeb: false),
        throwsA(isA<StateError>()),
      );
    });
  });
}
