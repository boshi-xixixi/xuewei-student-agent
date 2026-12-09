/// 课件学习技能的领域模型。
///
/// 结构化练习只存在于当前页面，不复用普通问答会话模型，
/// 避免把题目、答案翻转状态和复习卡保存状态误写成聊天消息。
library;

import 'assistant.dart';

/// 从 `material:<chunk-id>` 中提取检索分块 ID。
///
/// 空引用、其他来源或缺少前缀时返回 null，界面据此禁止保存复习卡。
String? learningChunkIdFromRef(String? sourceRef) {
  final ref = sourceRef?.trim() ?? '';
  const prefix = 'material:';
  if (!ref.startsWith(prefix)) return null;
  final chunkId = ref.substring(prefix.length).trim();
  return chunkId.isEmpty ? null : chunkId;
}

/// 一个可手动选择的学习方法。
class LearningSkill {
  const LearningSkill({
    required this.id,
    required this.name,
    required this.description,
    required this.method,
    required this.inputPlaceholder,
    required this.suggestedPrompt,
    required this.version,
    this.requiresCourse = true,
  });

  final String id;
  final String name;
  final String description;
  final String method;
  final String inputPlaceholder;
  final String suggestedPrompt;
  final String version;
  final bool requiresCourse;

  /// 首版两个技能的内置说明；目录接口暂时失败时仍可展示已知入口。
  static const List<LearningSkill> builtIn = <LearningSkill>[
    LearningSkill(
      id: 'quiz',
      name: '课件自测',
      description: '先回忆，再查看答案、解析和课件页码。',
      method: '主动回忆',
      inputPlaceholder: '想测哪一章、哪个概念？也可以直接写“测第三章”',
      suggestedPrompt: '根据本课已解析课件，出 3 道覆盖核心概念的自测题。',
      version: 'builtin',
    ),
    LearningSkill(
      id: 'feynman',
      name: '费曼讲解',
      description: '用通俗语言解释概念，再通过检查问题确认是否讲清楚。',
      method: '费曼学习法',
      inputPlaceholder: '选一个想弄懂的概念，例如“偏导数和导数有什么区别”',
      suggestedPrompt: '请用费曼方式讲解这个概念，并追问我是否真正理解。',
      version: 'builtin',
    ),
  ];

  /// 按技能 ID 取内置说明，未知 ID 回退到自测以保证输入区可用。
  static LearningSkill byId(String id) => builtIn.firstWhere(
    (skill) => skill.id == id,
    orElse: () => builtIn.first,
  );

  /// 解析 `/assistant/skills` 返回的目录项。
  factory LearningSkill.fromJson(Map<String, dynamic> json) {
    return LearningSkill(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      method: json['method']?.toString() ?? '',
      inputPlaceholder: json['input_placeholder']?.toString() ?? '',
      suggestedPrompt: json['suggested_prompt']?.toString() ?? '',
      version: json['version']?.toString() ?? '',
      requiresCourse: json['requires_course'] as bool? ?? true,
    );
  }
}

/// 一道先作答、后翻转的课件自测题。
class LearningQuizQuestion {
  const LearningQuizQuestion({
    required this.id,
    required this.prompt,
    required this.answer,
    this.explanation,
    this.knowledgePoint,
    this.sourceRef = '',
  });

  final String id;
  final String prompt;
  final String answer;
  final String? explanation;
  final String? knowledgePoint;

  /// 后端已校验的课件分块引用，格式为 `material:<chunk-id>`。
  final String sourceRef;

  /// 保存复习卡所需的分块 ID；无效引用为 null。
  String? get chunkId => learningChunkIdFromRef(sourceRef);

  /// 解析单道题；可选字段缺失时不影响题干和参考答案展示。
  factory LearningQuizQuestion.fromJson(Map<String, dynamic> json) {
    return LearningQuizQuestion(
      id: json['id']?.toString() ?? '',
      prompt: json['prompt']?.toString() ?? '',
      answer: json['answer']?.toString() ?? '',
      explanation: json['explanation']?.toString(),
      knowledgePoint: json['knowledge_point']?.toString(),
      sourceRef: json['source_ref']?.toString() ?? '',
    );
  }
}

/// 费曼讲解后的概念与理解检查问题。
class FeynmanGuide {
  const FeynmanGuide({
    required this.concept,
    required this.checks,
    this.followUpPrompt,
  });

  final String concept;
  final List<String> checks;
  final String? followUpPrompt;

  /// 解析费曼结构，兼容旧响应缺少追问提示的情况。
  factory FeynmanGuide.fromJson(Map<String, dynamic> json) {
    return FeynmanGuide(
      concept: json['concept']?.toString() ?? '',
      checks: (json['checks'] as List? ?? const <Object>[])
          .map((item) => item.toString())
          .where((item) => item.trim().isNotEmpty)
          .toList(growable: false),
      followUpPrompt: json['follow_up_prompt']?.toString(),
    );
  }
}

/// 与技能响应一起返回的结构化学习内容。
class LearningContent {
  const LearningContent({
    required this.skillId,
    required this.title,
    required this.instruction,
    required this.questions,
    this.feynman,
  });

  final String skillId;
  final String title;
  final String instruction;
  final List<LearningQuizQuestion> questions;
  final FeynmanGuide? feynman;

  /// 解析题目列表和费曼引导，忽略类型不正确的列表项。
  factory LearningContent.fromJson(Map<String, dynamic> json) {
    final rawQuestions = json['questions'];
    final rawFeynman = json['feynman'];
    return LearningContent(
      skillId: json['skill_id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      instruction: json['instruction']?.toString() ?? '',
      questions: rawQuestions is List
          ? rawQuestions
                .whereType<Map>()
                .map(
                  (item) => LearningQuizQuestion.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .where((question) => question.prompt.isNotEmpty)
                .toList(growable: false)
          : const <LearningQuizQuestion>[],
      feynman: rawFeynman is Map
          ? FeynmanGuide.fromJson(Map<String, dynamic>.from(rawFeynman))
          : null,
    );
  }
}

/// 一次技能生成结果；来源沿用普通问答的课件来源结构。
class LearningSkillAnswer {
  const LearningSkillAnswer({
    required this.answer,
    required this.sources,
    required this.model,
    required this.skillId,
    required this.courseId,
    required this.learning,
  });

  final String answer;
  final List<AssistantSource> sources;
  final String model;
  final String skillId;
  final String courseId;
  final LearningContent learning;

  /// 解析完整技能响应，来源中的 chunk ID 可用于匹配题目页码。
  factory LearningSkillAnswer.fromJson(Map<String, dynamic> json) {
    final rawSources = json['sources'];
    final rawLearning = json['learning'];
    return LearningSkillAnswer(
      answer: json['answer']?.toString() ?? '',
      sources: rawSources is List
          ? rawSources
                .map(AssistantSource.fromJson)
                .whereType<AssistantSource>()
                .toList(growable: false)
          : const <AssistantSource>[],
      model: json['model']?.toString() ?? '',
      skillId: json['skill_id']?.toString() ?? '',
      courseId: json['course_id']?.toString() ?? '',
      learning: rawLearning is Map
          ? LearningContent.fromJson(Map<String, dynamic>.from(rawLearning))
          : const LearningContent(
              skillId: '',
              title: '',
              instruction: '',
              questions: <LearningQuizQuestion>[],
            ),
    );
  }

  /// 按题目分块 ID 找后端校验过的来源，用于展示资料名和页码。
  AssistantSource? sourceForQuestion(LearningQuizQuestion question) {
    final chunkId = question.chunkId;
    if (chunkId == null) return null;
    for (final source in sources) {
      if (source.id == chunkId) return source;
    }
    return null;
  }
}

/// 费曼追问时携带的一条本轮历史。
class LearningHistoryTurn {
  const LearningHistoryTurn({required this.role, required this.content});

  /// user / assistant
  final String role;
  final String content;

  /// 转换为后端要求的 `{role, content}`，不携带来源或卡片状态。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'role': role,
    'content': content,
  };
}

/// 从课件自测题创建复习卡的请求体。
///
/// 后端不支持 explanation 字段，因此这里刻意不声明、也不发送解析；
/// 资料归属由后端依据 chunk ID 校验并补全。
class ReviewCardDraft {
  const ReviewCardDraft({
    required this.courseId,
    required this.question,
    required this.answer,
    required this.tags,
    required this.sourceChunkId,
    this.knowledgePoints = const <String>[],
    this.pageStart,
    this.pageEnd,
  });

  final String courseId;
  final String question;
  final String answer;
  final List<String> tags;
  final String sourceChunkId;
  final List<String> knowledgePoints;
  final int? pageStart;
  final int? pageEnd;

  /// 由自测题和已校验来源构造卡片，标签固定为“课件自测”。
  factory ReviewCardDraft.fromQuiz({
    required String courseId,
    required LearningQuizQuestion question,
    AssistantSource? source,
  }) {
    final knowledgePoint = question.knowledgePoint?.trim() ?? '';
    return ReviewCardDraft(
      courseId: courseId,
      question: question.prompt,
      answer: question.answer,
      tags: const <String>['课件自测'],
      sourceChunkId: question.chunkId ?? '',
      knowledgePoints: knowledgePoint.isEmpty
          ? const <String>[]
          : <String>[knowledgePoint],
      pageStart: source?.pageStart,
      pageEnd: source?.pageEnd,
    );
  }

  /// 生成 `/review/cards` 请求体；省略可空资料、证据和页码字段。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'course_id': courseId,
    'question': question.trim(),
    'answer': answer.trim(),
    'tags': tags,
    'knowledge_points': knowledgePoints,
    'source_type': 'material_chunk',
    'source_id': sourceChunkId,
    if (pageStart != null) 'page_start': pageStart,
    if (pageEnd != null) 'page_end': pageEnd,
    'status': 'confirmed',
  };
}
