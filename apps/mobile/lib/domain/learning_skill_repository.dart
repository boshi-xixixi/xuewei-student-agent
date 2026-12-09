/// 学习技能与课件复习卡的数据仓库契约。
library;

import 'learning_skill.dart';

/// 学习技能仓库；测试可用假实现，避免访问真实后端。
abstract interface class LearningSkillRepository {
  /// 读取当前账号可用的学习技能目录。
  Future<List<LearningSkill>> skills();

  /// 在指定课程的已解析课件范围内生成结构化学习内容。
  Future<LearningSkillAnswer> chat({
    required String skillId,
    required String courseId,
    required String question,
    List<LearningHistoryTurn> history = const <LearningHistoryTurn>[],
    int? questionCount,
  });

  /// 把一道有真实课件分块来源的题保存为已确认复习卡。
  Future<void> saveReviewCard(ReviewCardDraft draft);
}
