import 'dart:async';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/api_config.dart';
import '../core/api_error.dart';
import '../models/health_status.dart';
import '../models/memory_models.dart';
import '../models/search_models.dart';

const demoUserId = '00000000-0000-0000-0000-000000000001';

/// Dynamic API base URL provider allowing in-app updates for different testing environments.
final apiBaseUrlProvider = StateProvider<String>((ref) => defaultApiBaseUrl());

/// Dio client provider that automatically updates when [apiBaseUrlProvider] changes.
final dioProvider = Provider<Dio>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  return createApiClient(baseUrl);
});

// ---------------------------------------------------------------------------
// Health
// ---------------------------------------------------------------------------

final healthProvider = FutureProvider.autoDispose<HealthStatus>((ref) async {
  final dio = ref.watch(dioProvider);
  final stopwatch = Stopwatch()..start();
  final response = await dio.get<Map<String, dynamic>>('/health');
  stopwatch.stop();
  return HealthStatus.fromJson(
    response.data ?? const <String, dynamic>{},
    latencyMs: stopwatch.elapsedMilliseconds,
  );
});

// ---------------------------------------------------------------------------
// Semantic Search
// ---------------------------------------------------------------------------

final searchControllerProvider =
    AsyncNotifierProvider<SearchController, SearchResponse?>(SearchController.new);

class SearchController extends AsyncNotifier<SearchResponse?> {
  @override
  FutureOr<SearchResponse?> build() => null;

  Future<void> search({
    required String query,
    String userId = demoUserId,
    int topK = 5,
    double minSimilarity = 0.2,
  }) async {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) {
      state = const AsyncData(null);
      return;
    }

    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final dio = ref.read(dioProvider);
      final payload = SearchRequest(
        query: trimmedQuery,
        userId: userId,
        topK: topK,
        minSimilarity: minSimilarity,
      );
      final response = await dio.post<Map<String, dynamic>>(
        '/api/v1/memories/search',
        data: payload.toJson(),
      );
      final data = response.data;
      if (data == null) {
        throw const FormatException('Server returned an empty search response.');
      }
      return SearchResponse.fromJson(data);
    });
  }
}

// ---------------------------------------------------------------------------
// Document Upload
// ---------------------------------------------------------------------------

class UploadResult {
  final String memoryId;
  final String filename;
  final String status;

  const UploadResult({
    required this.memoryId,
    required this.filename,
    required this.status,
  });
}

final uploadControllerProvider =
    AsyncNotifierProvider<UploadController, UploadResult?>(UploadController.new);

/// Builds a [MultipartFile] from a [PlatformFile] safely across Web, Mobile, and Desktop.
///
/// Checks [PlatformFile.bytes] first so [PlatformFile.path] (which throws on Web when
/// `kIsWeb` is true) is never accessed unnecessarily. Falls back to [PlatformFile.path]
/// and [PlatformFile.readStream] only when `!isWeb`.
Future<MultipartFile> buildUploadMultipartFile(
  PlatformFile file, {
  bool isWeb = kIsWeb,
}) async {
  final bytes = file.bytes;
  if (bytes != null) {
    if (bytes.isEmpty) {
      throw ArgumentError(
        'Selected file "${file.name}" is empty (0 bytes). Please select a non-empty file.',
      );
    }
    return MultipartFile.fromBytes(bytes, filename: file.name);
  }

  if (!isWeb) {
    final path = file.path;
    if (path != null && path.isNotEmpty) {
      return MultipartFile.fromFile(path, filename: file.name);
    }

    final stream = file.readStream;
    if (stream != null) {
      if (file.size <= 0) {
        throw ArgumentError(
          'Selected file "${file.name}" is empty (0 bytes). Please select a non-empty file.',
        );
      }
      return MultipartFile.fromStream(
        () => stream,
        file.size,
        filename: file.name,
      );
    }
  }

  throw StateError(
    isWeb
        ? 'Could not read bytes for "${file.name}" in browser. Please re-select the file.'
        : 'Selected file "${file.name}" has no readable bytes, path, or stream. Please re-select the file.',
  );
}

class UploadController extends AsyncNotifier<UploadResult?> {
  @override
  FutureOr<UploadResult?> build() => null;

  void reset() => state = const AsyncData(null);

  Future<void> upload({
    required PlatformFile file,
    String userId = demoUserId,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final dio = ref.read(dioProvider);
      final multipartFile = await buildUploadMultipartFile(file);
      final formData = FormData.fromMap({'file': multipartFile});

      final response = await dio.post<Map<String, dynamic>>(
        '/api/v1/memories/upload',
        queryParameters: {'user_id': userId},
        data: formData,
        options: Options(
          receiveTimeout: const Duration(seconds: 60),
          sendTimeout: const Duration(seconds: 30),
        ),
      );

      final data = response.data;
      if (data == null) {
        throw const FormatException(
          'Server returned an empty or invalid response after upload.',
        );
      }
      final result = UploadResult(
        memoryId: data['id'] as String? ?? '',
        filename: data['original_filename'] as String? ?? file.name,
        status: data['status'] as String? ?? 'uploaded',
      );

      // Invalidate the memories list so any uploaded document shows up immediately
      ref.invalidate(memoriesListProvider);

      return result;
    });
  }
}

// ---------------------------------------------------------------------------
// Memory List & Delete
// ---------------------------------------------------------------------------

final memoriesListProvider =
    FutureProvider.autoDispose<List<MemoryItem>>((ref) async {
  final dio = ref.watch(dioProvider);
  final response = await dio.get<Map<String, dynamic>>(
    '/api/v1/memories',
    queryParameters: {
      'user_id': demoUserId,
      'limit': 50,
    },
  );
  final data = response.data;
  if (data == null) {
    throw const FormatException('Server returned an empty memories list.');
  }
  final listResponse = MemoryListResponse.fromJson(data);
  return listResponse.items;
});

class DeleteMemoryResult {
  const DeleteMemoryResult({
    required this.success,
    this.errorMessage,
  });

  final bool success;
  final String? errorMessage;
}

Future<DeleteMemoryResult> performDeleteMemory(
  Dio dio,
  String memoryId, {
  String userId = demoUserId,
}) async {
  try {
    await dio.delete<Map<String, dynamic>>(
      '/api/v1/memories/$memoryId',
      queryParameters: {'user_id': userId},
    );
    return const DeleteMemoryResult(success: true);
  } catch (error) {
    return DeleteMemoryResult(
      success: false,
      errorMessage: formatApiError(error),
    );
  }
}

Future<DeleteMemoryResult> deleteMemoryDocument(
  WidgetRef ref,
  String memoryId,
) async {
  final dio = ref.read(dioProvider);
  final result = await performDeleteMemory(dio, memoryId);
  if (result.success) {
    ref.invalidate(memoriesListProvider);
  }
  return result;
}
