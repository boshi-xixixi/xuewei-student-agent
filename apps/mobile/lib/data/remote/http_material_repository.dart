/// 课程资料 HTTP 实现：multipart 上传、带鉴权下载和删除。
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/material.dart';
import 'api_client.dart';

/// 真实课程资料仓库
class HttpMaterialRepository implements MaterialRepository {
  HttpMaterialRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<CourseMaterial>> list(String courseId) async {
    final data = await _api.get<List<dynamic>>('/courses/$courseId/materials');
    return data
        .whereType<Map>()
        .map((item) => CourseMaterial.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  @override
  Future<CourseMaterial> upload(
    String courseId,
    String filePath,
    String? fileName,
  ) async {
    final form = FormData();
    form.files.add(
      MapEntry(
        'file',
        await MultipartFile.fromFile(filePath, filename: fileName),
      ),
    );
    final json = await _api.post<Map<String, dynamic>>(
      '/courses/$courseId/materials',
      data: form,
      options: Options(
        contentType: 'multipart/form-data',
        receiveTimeout: const Duration(seconds: 120),
        sendTimeout: const Duration(seconds: 120),
      ),
    );
    return CourseMaterial.fromJson(json);
  }

  @override
  Future<CourseMaterial> reparse(CourseMaterial material) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/materials/${material.id}/parse',
    );
    return CourseMaterial.fromJson(json);
  }

  @override
  Future<String> download(CourseMaterial material) async {
    final directory = await getTemporaryDirectory();
    final safeName = material.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final target = p.join(directory.path, 'xuewei_materials', safeName);
    final file = File(target);
    await file.parent.create(recursive: true);
    await _api.dio.download(
      '/materials/${material.id}/download',
      target,
      options: Options(receiveTimeout: const Duration(seconds: 120)),
    );
    return target;
  }

  @override
  Future<void> delete(CourseMaterial material) async {
    await _api.delete<void>('/materials/${material.id}');
  }

  @override
  Future<CourseQAAnswer> ask(
    String courseId, {
    required String question,
    List<Map<String, String>> history = const [],
    List<String> materialIds = const [],
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/courses/$courseId/qa',
      data: <String, dynamic>{
        'question': question.trim(),
        'history': history,
        if (materialIds.isNotEmpty) 'material_ids': materialIds,
      },
      options: Options(receiveTimeout: const Duration(minutes: 2)),
    );
    return CourseQAAnswer.fromJson(json);
  }
}
