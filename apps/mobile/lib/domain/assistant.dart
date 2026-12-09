/// 学委问答的领域模型与仓库抽象。
library;

/// 一条用于多轮追问的消息
class AssistantChatMessage {
  const AssistantChatMessage({
    required this.role,
    required this.content,
    this.sources = const <AssistantSource>[],
    this.model,
  });

  /// user / assistant
  final String role;
  final String content;
  final List<AssistantSource> sources;
  final String? model;

  /// 解析历史消息，并保留回答当时的来源快照。
  factory AssistantChatMessage.fromJson(Map<String, dynamic> json) {
    final rawSources = json['sources'];
    return AssistantChatMessage(
      role: json['role'] as String? ?? 'assistant',
      content: json['content'] as String? ?? '',
      sources: rawSources is List
          ? rawSources
                .map(AssistantSource.fromJson)
                .whereType<AssistantSource>()
                .toList()
          : const <AssistantSource>[],
      model: json['model'] as String?,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'role': role,
    'content': content,
  };
}

/// 回答引用的真实业务记录
class AssistantSource {
  const AssistantSource({
    required this.type,
    required this.id,
    required this.title,
    this.detail,
    this.courseId,
    this.recordingId,
    this.materialId,
    this.materialName,
    this.quote,
    this.pageStart,
    this.pageEnd,
  });

  final String type;
  final String id;
  final String title;
  final String? detail;

  /// 以下字段用于精确定位原始记录；旧后端未返回时为 null。
  final String? courseId;
  final String? recordingId;
  final String? materialId;
  final String? materialName;
  final String? quote;
  final int? pageStart;
  final int? pageEnd;

  /// 来源类型的中文标签
  String get typeLabel => switch (type) {
    'ddl' => '待办',
    'course' => '课程',
    'notice' => '通知',
    'minutes' => '纪要',
    _ => '依据',
  };

  /// 从后端来源 JSON 解析，忽略缺字段的异常记录。
  static AssistantSource? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final type = raw['type'];
    final id = raw['id'];
    final title = raw['title'];
    if (type is! String || id is! String || title is! String) return null;
    int? page(Object? value) =>
        value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
    return AssistantSource(
      type: type,
      id: id,
      title: title,
      detail: raw['detail'] as String?,
      courseId: raw['course_id']?.toString(),
      recordingId: raw['recording_id']?.toString(),
      materialId: raw['material_id']?.toString(),
      materialName: raw['material_name']?.toString(),
      quote: raw['quote']?.toString(),
      pageStart: page(raw['page_start']),
      pageEnd: page(raw['page_end']),
    );
  }
}

/// 一次完整问答结果
class AssistantAnswer {
  const AssistantAnswer({
    required this.answer,
    required this.sources,
    required this.model,
    required this.scope,
    this.conversationId,
  });

  final String answer;
  final List<AssistantSource> sources;
  final String model;
  final String scope;
  final String? conversationId;

  /// 解析后端响应；来源 ID 已由后端校验，前端只负责展示和跳转。
  factory AssistantAnswer.fromJson(Map<String, dynamic> json) {
    final rawSources = json['sources'];
    return AssistantAnswer(
      answer: json['answer'] as String? ?? '',
      sources: rawSources is List
          ? rawSources
                .map(AssistantSource.fromJson)
                .whereType<AssistantSource>()
                .toList()
          : const <AssistantSource>[],
      model: json['model'] as String? ?? '',
      scope: json['scope'] as String? ?? '仅依据你的课表、待办、通知和已生成纪要回答',
      conversationId: json['conversation_id']?.toString(),
    );
  }
}

/// 一条历史会话摘要。
class AssistantConversation {
  const AssistantConversation({
    required this.id,
    required this.title,
    required this.updatedAt,
    this.courseId,
  });

  final String id;
  final String title;
  final DateTime updatedAt;
  final String? courseId;

  /// 解析会话列表项，兼容缺少时间的旧数据。
  factory AssistantConversation.fromJson(Map<String, dynamic> json) {
    return AssistantConversation(
      id: json['id'].toString(),
      title: json['title'] as String? ?? '新的问答',
      updatedAt:
          DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      courseId: json['course_id']?.toString(),
    );
  }
}

/// 问答仓库；Mock 与真实 HTTP 分别实现。
abstract interface class AssistantRepository {
  /// 提交问题和最近对话，返回带真实来源的回答。
  ///
  /// [conversationId] 为空时由后端创建新会话；返回结果会带会话 ID。
  Future<AssistantAnswer> ask({
    required String question,
    required List<AssistantChatMessage> history,
    String? conversationId,
    String? courseId,
  });

  /// 获取最近的历史会话。
  Future<List<AssistantConversation>> conversations({int limit = 30});

  /// 读取会话中的原始问答消息。
  Future<List<AssistantChatMessage>> conversationMessages(String id);

  /// 删除指定历史会话。
  Future<void> deleteConversation(String id);
}
