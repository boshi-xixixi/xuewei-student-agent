/// 错题/好题收藏与 OCR 候选领域模型。
library;

/// 一道题目；题干和答案都由用户确认后保存。
class QuestionItem {
  const QuestionItem({
    required this.id,
    required this.type,
    required this.stem,
    required this.answer,
    required this.analysis,
    required this.tags,
    required this.mediaCount,
    required this.createdAt,
  });

  final String id;

  /// wrong / good。
  final String type;
  final String stem;
  final String? answer;
  final String? analysis;
  final List<String> tags;
  final int mediaCount;
  final DateTime? createdAt;

  bool get isWrong => type == 'wrong';

  /// 列表标题优先使用题干，没有题干时显示图片收藏状态。
  String get displayTitle {
    final text = stem.trim();
    if (text.isNotEmpty) return text;
    return mediaCount > 0 ? '图片题目，待确认题干' : '未填写题干';
  }

  /// 解析题目列表或详情；列表不返回 media 时按零张处理。
  factory QuestionItem.fromJson(Map<String, dynamic> json) {
    final tags = json['tags'];
    final media = json['media'];
    return QuestionItem(
      id: json['id']?.toString() ?? '',
      type: json['question_type']?.toString() ?? 'wrong',
      stem: json['stem']?.toString() ?? '',
      answer: json['answer']?.toString(),
      analysis: json['analysis']?.toString(),
      tags: tags is List ? tags.whereType<String>().toList() : const <String>[],
      mediaCount: media is List ? media.length : 0,
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
    );
  }
}

/// OCR 识别出的候选文本；调用方必须让用户确认后才写入题干。
class OcrCandidate {
  const OcrCandidate({required this.mediaId, required this.text});

  final String mediaId;
  final String text;

  /// 解析 OCR 响应并校验媒体 ID。
  factory OcrCandidate.fromJson(Map<String, dynamic> json) {
    return OcrCandidate(
      mediaId: json['media_id']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
    );
  }
}
