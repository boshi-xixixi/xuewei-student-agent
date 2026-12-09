/// 学习技能 HTTP 仓库。
library;

import 'package:dio/dio.dart';

import '../../domain/learning_skill.dart';
import '../../domain/learning_skill_repository.dart';
import 'api_client.dart';

/// 连接 `/assistant/skills` 与 `/review/cards` 的真实实现。
class HttpLearningSkillRepository implements LearningSkillRepository {
  const HttpLearningSkillRepository(this._api);

  final ApiClient _api;

  /// 读取技能目录；接口异常交由页面展示并允许重试。
  @override
  Future<List<LearningSkill>> skills() async {
    final items = await _api.get<List<dynamic>>('/assistant/skills');
    return items
        .whereType<Map>()
        .map((item) => LearningSkill.fromJson(Map<String, dynamic>.from(item)))
        .where((skill) => skill.id.isNotEmpty)
        .toList(growable: false);
  }

  /// 发起课件限定生成；只发送最近六条历史，不创建普通问答会话。
  @override
  Future<LearningSkillAnswer> chat({
    required String skillId,
    required String courseId,
    required String question,
    List<LearningHistoryTurn> history = const <LearningHistoryTurn>[],
    int? questionCount,
  }) async {
    final recent = history.length > 6
        ? history.sublist(history.length - 6)
        : history;
    final json = await _api.post<Map<String, dynamic>>(
      '/assistant/skills/chat',
      options: Options(receiveTimeout: const Duration(seconds: 120)),
      data: <String, dynamic>{
        'skill_id': skillId,
        'course_id': courseId,
        'question': question.trim(),
        'history': recent.map((turn) => turn.toJson()).toList(),
        'question_count': ?questionCount,
      },
    );
    return LearningSkillAnswer.fromJson(json);
  }

  /// 保存课件题卡；不传 explanation、evidence 和 source_material_id，
  /// 这些字段由后端按来源校验后处理或保持为空。
  @override
  Future<void> saveReviewCard(ReviewCardDraft draft) async {
    await _api.post<Map<String, dynamic>>(
      '/review/cards',
      data: draft.toJson(),
    );
  }
}
