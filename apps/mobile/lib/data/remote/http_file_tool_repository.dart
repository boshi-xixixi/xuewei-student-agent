/// 文件工具 HTTP 实现：multipart 创建任务、轮询、下载和加入课程资料。
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/file_tool.dart';
import 'api_client.dart';

/// 文件工具仓库接口。
abstract interface class FileToolRepository {
  /// 创建处理任务；[pages] 仅 PDF 拆分使用，例如 "1-3,5"。
  Future<FileJob> createJob({
    required FileOperation operation,
    required List<String> filePaths,
    String? pages,
    String? clientJobId,
  });

  /// 查询任务最新状态。
  Future<FileJob> getJob(String id);

  /// 查询最近任务，便于离开页面后找回结果。
  Future<List<FileJob>> listRecentJobs({int limit = 10});

  /// 下载成功结果到应用临时目录，返回本地路径。
  Future<String> downloadResult(FileJob job);

  /// 把成功结果复制到指定课程资料。
  Future<void> importToCourse({required FileJob job, required String courseId});
}

/// 真实后端文件任务实现。
class HttpFileToolRepository implements FileToolRepository {
  HttpFileToolRepository(this._api);

  final ApiClient _api;

  @override
  Future<FileJob> createJob({
    required FileOperation operation,
    required List<String> filePaths,
    String? pages,
    String? clientJobId,
  }) async {
    final form = FormData();
    form.fields.add(MapEntry('operation', operation.apiValue));
    if (pages != null && pages.trim().isNotEmpty) {
      form.fields.add(
        MapEntry(
          'options',
          jsonEncode(<String, dynamic>{'pages': pages.trim()}),
        ),
      );
    }
    if (clientJobId != null && clientJobId.isNotEmpty) {
      form.fields.add(MapEntry('client_job_id', clientJobId));
    }

    for (final path in filePaths) {
      final file = File(path);
      if (!await file.exists()) {
        throw const ApiException(
          code: 'FILE_MISSING',
          message: '选择的文件不存在，请重新选择',
        );
      }
      form.files.add(
        MapEntry(
          'files',
          await MultipartFile.fromFile(path, filename: p.basename(path)),
        ),
      );
    }

    try {
      final json = await _api.post<Map<String, dynamic>>(
        '/file-tools/jobs',
        data: form,
        options: Options(
          contentType: 'multipart/form-data',
          receiveTimeout: const Duration(minutes: 2),
          sendTimeout: const Duration(minutes: 2),
        ),
      );
      return FileJob.fromJson(json);
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) {
        throw const ApiException(
          code: 'FILE_SERVICE_UNAVAILABLE',
          message: '当前服务器尚未开放文件处理服务，请稍后再试',
        );
      }
      rethrow;
    }
  }

  @override
  Future<FileJob> getJob(String id) async {
    final json = await _api.get<Map<String, dynamic>>('/file-tools/jobs/$id');
    return FileJob.fromJson(json);
  }

  @override
  Future<List<FileJob>> listRecentJobs({int limit = 10}) async {
    final json = await _api.get<Map<String, dynamic>>(
      '/file-tools/jobs',
      query: <String, dynamic>{'page': 1, 'page_size': limit},
    );
    final items = json['items'] as List? ?? const [];
    return items
        .whereType<Map>()
        .map((item) => FileJob.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  @override
  Future<String> downloadResult(FileJob job) async {
    final directory = await getTemporaryDirectory();
    final safeName = (job.resultName ?? '${job.operation.apiValue}.pdf')
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final target = p.join(directory.path, 'xuewei_file_tools', safeName);
    await File(target).parent.create(recursive: true);
    await _api.dio.download(
      '/file-tools/jobs/${job.id}/download',
      target,
      options: Options(receiveTimeout: const Duration(minutes: 2)),
    );
    return target;
  }

  @override
  Future<void> importToCourse({
    required FileJob job,
    required String courseId,
  }) async {
    await _api.post<Map<String, dynamic>>(
      '/file-tools/jobs/${job.id}/import-material',
      query: <String, dynamic>{'course_id': courseId},
    );
  }
}
