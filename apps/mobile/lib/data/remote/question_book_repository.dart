/// 错题/好题、图片上传和 OCR 候选的真实 HTTP 仓库。
library;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/question_book.dart';
import 'api_client.dart';

/// 题目数据访问接口，测试可替换为内存实现。
abstract interface class QuestionBookRepository {
  /// 按类型读取最近题目；type 为 all/wrong/good。
  Future<List<QuestionItem>> list({String type = 'wrong'});

  /// 创建题目并返回真实 ID。
  Future<QuestionItem> create({
    required String type,
    required String stem,
    String? answer,
    String? analysis,
  });

  /// 修改题干、答案或分析；OCR 候选只有确认后才调用。
  Future<QuestionItem> update(
    String id, {
    String? type,
    String? stem,
    String? answer,
    String? analysis,
  });

  /// 上传题目图片并返回媒体 ID。
  Future<String> uploadImage(String questionId, String filePath, String fileName);

  /// 识别指定图片，只返回候选文本，不自动覆盖题干。
  Future<OcrCandidate> recognizeImage(String questionId, String mediaId);
}

/// 使用受保护的 `/questions` 接口。
class HttpQuestionBookRepository implements QuestionBookRepository {
  HttpQuestionBookRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<QuestionItem>> list({String type = 'wrong'}) async {
    final json = await _api.get<Map<String, dynamic>>(
      '/questions',
      query: <String, dynamic>{
        if (type != 'all') 'question_type': type,
        'page': 1,
        'page_size': 50,
      },
    );
    final items = json['items'];
    return items is List
        ? items
              .whereType<Map>()
              .map((item) => QuestionItem.fromJson(Map<String, dynamic>.from(item)))
              .toList()
        : const <QuestionItem>[];
  }

  @override
  Future<QuestionItem> create({
    required String type,
    required String stem,
    String? answer,
    String? analysis,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/questions',
      data: <String, dynamic>{
        'question_type': type,
        'stem': stem,
        if (answer != null && answer.trim().isNotEmpty) 'answer': answer.trim(),
        if (analysis != null && analysis.trim().isNotEmpty)
          'analysis': analysis.trim(),
      },
    );
    return QuestionItem.fromJson(json);
  }

  @override
  Future<QuestionItem> update(
    String id, {
    String? type,
    String? stem,
    String? answer,
    String? analysis,
  }) async {
    final json = await _api.patch<Map<String, dynamic>>(
      '/questions/$id',
      data: <String, dynamic>{
        'question_type': ?type,
        'stem': ?stem,
        'answer': ?answer,
        'analysis': ?analysis,
      },
    );
    return QuestionItem.fromJson(json);
  }

  @override
  Future<String> uploadImage(
    String questionId,
    String filePath,
    String fileName,
  ) async {
    final form = FormData();
    form.files.add(
      MapEntry(
        'file',
        await MultipartFile.fromFile(filePath, filename: fileName),
      ),
    );
    final json = await _api.post<Map<String, dynamic>>(
      '/questions/$questionId/media',
      data: form,
      options: Options(
        contentType: 'multipart/form-data',
        sendTimeout: const Duration(seconds: 120),
        receiveTimeout: const Duration(seconds: 120),
      ),
    );
    return json['id']?.toString() ?? '';
  }

  @override
  Future<OcrCandidate> recognizeImage(String questionId, String mediaId) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/questions/$questionId/media/$mediaId/ocr',
      options: Options(receiveTimeout: const Duration(seconds: 120)),
    );
    return OcrCandidate.fromJson(json);
  }
}

/// 题目仓库 Provider；Mock 模式也不伪造 OCR 成功。
final questionBookRepositoryProvider = Provider<QuestionBookRepository>((ref) {
  return HttpQuestionBookRepository(ref.watch(apiClientProvider));
});
