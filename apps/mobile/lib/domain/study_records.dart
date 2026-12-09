/// 考试、成绩与专注会话的领域模型。
library;

/// 考试安排。
class ExamRecord {
  const ExamRecord({
    required this.id,
    required this.courseId,
    required this.title,
    required this.startAt,
    this.courseName,
    this.endAt,
    this.location,
    this.seat,
    this.scopeText,
    this.status = 'scheduled',
  });

  final String id;
  final String courseId;
  final String title;
  final String? courseName;
  final DateTime startAt;
  final DateTime? endAt;
  final String? location;
  final String? seat;
  final String? scopeText;
  final String status;

  /// 从考试接口 JSON 转换。
  factory ExamRecord.fromJson(Map<String, dynamic> json) {
    return ExamRecord(
      id: json['id']?.toString() ?? '',
      courseId: json['course_id']?.toString() ?? '',
      title: json['title']?.toString() ?? '考试',
      courseName: json['course_name']?.toString(),
      startAt:
          DateTime.tryParse(json['start_at']?.toString() ?? '') ??
          DateTime.now(),
      endAt: DateTime.tryParse(json['end_at']?.toString() ?? ''),
      location: json['location']?.toString(),
      seat: json['seat']?.toString(),
      scopeText: json['scope_text']?.toString(),
      status: json['status']?.toString() ?? 'scheduled',
    );
  }
}

/// 一条课程成绩。
class GradeRecord {
  const GradeRecord({
    required this.id,
    required this.courseId,
    required this.score,
    required this.credits,
    required this.isPassed,
    this.courseName,
    this.gradeType = 'final',
    this.examBatch,
  });

  final String id;
  final String courseId;
  final String? courseName;
  final double score;
  final double credits;
  final bool isPassed;
  final String gradeType;
  final String? examBatch;

  /// 从成绩接口 JSON 转换，兼容数字或数字字符串。
  factory GradeRecord.fromJson(Map<String, dynamic> json) {
    return GradeRecord(
      id: json['id']?.toString() ?? '',
      courseId: json['course_id']?.toString() ?? '',
      courseName: json['course_name']?.toString(),
      score: double.tryParse(json['score']?.toString() ?? '') ?? 0,
      credits: double.tryParse(json['credits']?.toString() ?? '') ?? 0,
      isPassed: json['is_passed'] == true,
      gradeType: json['grade_type']?.toString() ?? 'final',
      examBatch: json['exam_batch']?.toString(),
    );
  }
}

/// 服务端成绩汇总；gpa 规则由后端按学校配置计算。
class GradeSummary {
  const GradeSummary({
    required this.hasData,
    required this.recordCount,
    required this.courseCount,
    required this.attemptedCredits,
    required this.earnedCredits,
    required this.weightedAverage,
    required this.gpa,
    required this.scale,
    this.ruleWarning = '',
    this.recordPolicyDescription = '',
  });

  final bool hasData;
  final int recordCount;
  final int courseCount;
  final double attemptedCredits;
  final double earnedCredits;
  final double weightedAverage;
  final double gpa;
  final double scale;
  final String ruleWarning;
  final String recordPolicyDescription;

  /// 空汇总，用于接口不可用时不伪造数值。
  static const empty = GradeSummary(
    hasData: false,
    recordCount: 0,
    courseCount: 0,
    attemptedCredits: 0,
    earnedCredits: 0,
    weightedAverage: 0,
    gpa: 0,
    scale: 5,
  );

  /// 从汇总接口 JSON 转换。
  factory GradeSummary.fromJson(Map<String, dynamic> json) {
    double number(String key) =>
        double.tryParse(json[key]?.toString() ?? '') ?? 0;
    int integer(String key) => int.tryParse(json[key]?.toString() ?? '') ?? 0;
    return GradeSummary(
      hasData: json['has_data'] == true,
      recordCount: integer('record_count'),
      courseCount: integer('course_count'),
      attemptedCredits: number('attempted_credits'),
      earnedCredits: number('earned_credits'),
      weightedAverage: number('weighted_average'),
      gpa: number('gpa'),
      scale: number('scale') == 0 ? 5 : number('scale'),
      ruleWarning: json['rule_warning']?.toString() ?? '',
      recordPolicyDescription:
          json['record_policy_description']?.toString() ?? '',
    );
  }
}

/// 云端专注会话；事件接口均按会话 ID 操作。
class FocusSessionRecord {
  const FocusSessionRecord({
    required this.id,
    required this.status,
    required this.focusSeconds,
  });

  final String id;
  final String status;
  final int focusSeconds;

  /// 从专注接口 JSON 转换。
  factory FocusSessionRecord.fromJson(Map<String, dynamic> json) {
    return FocusSessionRecord(
      id: json['id']?.toString() ?? '',
      status: json['status']?.toString() ?? 'active',
      focusSeconds: int.tryParse(json['focus_seconds']?.toString() ?? '') ?? 0,
    );
  }
}

/// DDL 下的可执行子任务。
class SubtaskRecord {
  const SubtaskRecord({
    required this.id,
    required this.ddlId,
    required this.title,
    required this.status,
    required this.position,
    required this.actualSeconds,
    this.estimatedMinutes,
    this.evidence,
    this.completedAt,
  });

  final String id;
  final String ddlId;
  final String title;
  final String status;
  final int position;
  final int? estimatedMinutes;
  final int actualSeconds;
  final String? evidence;
  final DateTime? completedAt;

  /// 是否已经完成或被忽略。
  bool get isClosed => status == 'completed' || status == 'dismissed';

  /// 从子任务 JSON 转换。
  factory SubtaskRecord.fromJson(Map<String, dynamic> json) {
    return SubtaskRecord(
      id: json['id']?.toString() ?? '',
      ddlId: json['ddl_id']?.toString() ?? '',
      title: json['title']?.toString() ?? '子任务',
      status: json['status']?.toString() ?? 'pending',
      position: int.tryParse(json['position']?.toString() ?? '') ?? 0,
      estimatedMinutes: int.tryParse(
        json['estimated_minutes']?.toString() ?? '',
      ),
      actualSeconds:
          int.tryParse(json['actual_seconds']?.toString() ?? '') ?? 0,
      evidence: json['evidence']?.toString(),
      completedAt: DateTime.tryParse(json['completed_at']?.toString() ?? ''),
    );
  }
}

/// AI 拆任务候选；确认前只是建议，不是正式子任务。
class TaskCandidate {
  const TaskCandidate({
    required this.title,
    required this.estimatedMinutes,
    required this.evidence,
  });

  final String title;
  final int estimatedMinutes;
  final String evidence;

  /// 从 AI 候选 JSON 转换。
  factory TaskCandidate.fromJson(Map<String, dynamic> json) {
    return TaskCandidate(
      title: json['title']?.toString() ?? '',
      estimatedMinutes:
          int.tryParse(json['estimated_minutes']?.toString() ?? '') ?? 25,
      evidence: json['evidence']?.toString() ?? '',
    );
  }

  /// 转为确认接口所需 JSON。
  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'estimated_minutes': estimatedMinutes,
    'evidence': evidence,
  };
}

/// 今晚排序中的一个候选任务或子任务。
class TonightItem {
  const TonightItem({
    required this.ddlId,
    required this.title,
    required this.estimatedMinutes,
    required this.score,
    this.subtaskId,
    this.courseId,
    this.dueAt,
    this.reasons = const <String>[],
  });

  final String ddlId;
  final String? subtaskId;
  final String? courseId;
  final String title;
  final DateTime? dueAt;
  final int estimatedMinutes;
  final int score;
  final List<String> reasons;

  /// 从今晚建议 JSON 转换。
  factory TonightItem.fromJson(Map<String, dynamic> json) {
    return TonightItem(
      ddlId: json['ddl_id']?.toString() ?? '',
      subtaskId: json['subtask_id']?.toString(),
      courseId: json['course_id']?.toString(),
      title: json['title']?.toString() ?? '待办任务',
      dueAt: DateTime.tryParse(json['due_at']?.toString() ?? ''),
      estimatedMinutes:
          int.tryParse(json['estimated_minutes']?.toString() ?? '') ?? 25,
      score: int.tryParse(json['score']?.toString() ?? '') ?? 0,
      reasons: (json['reasons'] as List? ?? const <Object>[])
          .map((item) => item.toString())
          .toList(),
    );
  }

  /// 转为创建计划项所需的最小快照。
  PlanItemDraft toDraft() => PlanItemDraft(
    ddlId: ddlId,
    subtaskId: subtaskId,
    title: title,
    estimatedMinutes: estimatedMinutes,
  );
}

/// 今晚任务排序结果。
class TonightSuggestion {
  const TonightSuggestion({
    required this.date,
    required this.availableMinutes,
    required this.items,
    required this.deferredCount,
    this.ruleVersion = 'tonight-v1',
  });

  final String date;
  final int availableMinutes;
  final List<TonightItem> items;
  final int deferredCount;
  final String ruleVersion;

  /// 从今晚建议响应转换。
  factory TonightSuggestion.fromJson(Map<String, dynamic> json) {
    return TonightSuggestion(
      date: json['date']?.toString() ?? '',
      availableMinutes:
          int.tryParse(json['available_minutes']?.toString() ?? '') ?? 120,
      items: (json['items'] as List? ?? const <Object>[])
          .whereType<Map>()
          .map((item) => TonightItem.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      deferredCount:
          int.tryParse(json['deferred_count']?.toString() ?? '') ?? 0,
      ruleVersion: json['rule_version']?.toString() ?? 'tonight-v1',
    );
  }
}

/// 创建计划项时提交的任务关联与预计耗时。
class PlanItemDraft {
  const PlanItemDraft({
    required this.title,
    required this.estimatedMinutes,
    this.ddlId,
    this.subtaskId,
  });

  final String title;
  final int estimatedMinutes;
  final String? ddlId;
  final String? subtaskId;
}

/// 计划中的一个步骤；完成计划项不会自动完成所属 DDL。
class StudyPlanItem {
  const StudyPlanItem({
    required this.id,
    required this.title,
    required this.position,
    required this.estimatedMinutes,
    required this.actualSeconds,
    required this.status,
    this.ddlId,
    this.subtaskId,
    this.startedAt,
    this.completedAt,
    this.reasons = const <String>[],
  });

  final String id;
  final String? ddlId;
  final String? subtaskId;
  final String title;
  final int position;
  final int estimatedMinutes;
  final int actualSeconds;
  final String status;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final List<String> reasons;

  /// 从计划项 JSON 转换。
  factory StudyPlanItem.fromJson(Map<String, dynamic> json) {
    return StudyPlanItem(
      id: json['id']?.toString() ?? '',
      ddlId: json['ddl_id']?.toString(),
      subtaskId: json['subtask_id']?.toString(),
      title: json['title']?.toString() ?? '学习任务',
      position: int.tryParse(json['position']?.toString() ?? '') ?? 0,
      estimatedMinutes:
          int.tryParse(json['estimated_minutes']?.toString() ?? '') ?? 25,
      actualSeconds:
          int.tryParse(json['actual_seconds']?.toString() ?? '') ?? 0,
      status: json['status']?.toString() ?? 'pending',
      startedAt: DateTime.tryParse(json['started_at']?.toString() ?? ''),
      completedAt: DateTime.tryParse(json['completed_at']?.toString() ?? ''),
      reasons: (json['reasons'] as List? ?? const <Object>[])
          .map((item) => item.toString())
          .toList(),
    );
  }
}

/// 一天的学习计划及有序条目。
class StudyPlan {
  const StudyPlan({
    required this.id,
    required this.planDate,
    required this.title,
    required this.status,
    required this.availableMinutes,
    required this.items,
    this.confirmedAt,
    this.completedAt,
  });

  final String id;
  final String planDate;
  final String title;
  final String status;
  final int availableMinutes;
  final DateTime? confirmedAt;
  final DateTime? completedAt;
  final List<StudyPlanItem> items;

  /// 从计划详情或列表 JSON 转换。
  factory StudyPlan.fromJson(Map<String, dynamic> json) {
    return StudyPlan(
      id: json['id']?.toString() ?? '',
      planDate: json['plan_date']?.toString() ?? '',
      title: json['title']?.toString() ?? '学习计划',
      status: json['status']?.toString() ?? 'draft',
      availableMinutes:
          int.tryParse(json['available_minutes']?.toString() ?? '') ?? 120,
      confirmedAt: DateTime.tryParse(json['confirmed_at']?.toString() ?? ''),
      completedAt: DateTime.tryParse(json['completed_at']?.toString() ?? ''),
      items: (json['items'] as List? ?? const <Object>[])
          .whereType<Map>()
          .map(
            (item) => StudyPlanItem.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
    );
  }
}

/// 一张间隔复习卡。
class ReviewCard {
  const ReviewCard({
    required this.id,
    required this.question,
    required this.answer,
    required this.status,
    required this.nextReviewAt,
    required this.intervalDays,
    this.courseId,
    this.tags = const <String>[],
    this.knowledgePoints = const <String>[],
    this.evidence,
    this.pageStart,
    this.pageEnd,
    this.repetitions = 0,
  });

  final String id;
  final String? courseId;
  final String question;
  final String answer;
  final String status;
  final DateTime? nextReviewAt;
  final int intervalDays;
  final List<String> tags;
  final List<String> knowledgePoints;
  final String? evidence;
  final int? pageStart;
  final int? pageEnd;
  final int repetitions;

  /// 从复习卡 JSON 转换。
  factory ReviewCard.fromJson(Map<String, dynamic> json) {
    return ReviewCard(
      id: json['id']?.toString() ?? '',
      courseId: json['course_id']?.toString(),
      question: json['question']?.toString() ?? '',
      answer: json['answer']?.toString() ?? '',
      status: json['status']?.toString() ?? 'confirmed',
      nextReviewAt: DateTime.tryParse(json['next_review_at']?.toString() ?? ''),
      intervalDays: int.tryParse(json['interval_days']?.toString() ?? '') ?? 0,
      tags: (json['tags'] as List? ?? const <Object>[])
          .map((item) => item.toString())
          .toList(),
      knowledgePoints: (json['knowledge_points'] as List? ?? const <Object>[])
          .map((item) => item.toString())
          .toList(),
      evidence: json['evidence']?.toString(),
      pageStart: int.tryParse(json['page_start']?.toString() ?? ''),
      pageEnd: int.tryParse(json['page_end']?.toString() ?? ''),
      repetitions: int.tryParse(json['repetitions']?.toString() ?? '') ?? 0,
    );
  }
}

/// AI 生成的复习卡候选；尚未写入正式卡片。
class ReviewCandidate {
  const ReviewCandidate({
    required this.question,
    required this.answer,
    required this.evidence,
    this.pageStart,
    this.pageEnd,
  });

  final String question;
  final String answer;
  final String evidence;
  final int? pageStart;
  final int? pageEnd;

  /// 从 AI 复习候选 JSON 转换。
  factory ReviewCandidate.fromJson(Map<String, dynamic> json) {
    return ReviewCandidate(
      question: json['question']?.toString() ?? '',
      answer: json['answer']?.toString() ?? '',
      evidence: json['evidence']?.toString() ?? '',
      pageStart: int.tryParse(json['page_start']?.toString() ?? ''),
      pageEnd: int.tryParse(json['page_end']?.toString() ?? ''),
    );
  }
}

/// 今日到期复习队列。
class ReviewQueue {
  const ReviewQueue({required this.items, required this.totalDue});

  final List<ReviewCard> items;
  final int totalDue;

  /// 从队列响应转换。
  factory ReviewQueue.fromJson(Map<String, dynamic> json) {
    return ReviewQueue(
      items: (json['items'] as List? ?? const <Object>[])
          .whereType<Map>()
          .map((item) => ReviewCard.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      totalDue: int.tryParse(json['total_due']?.toString() ?? '') ?? 0,
    );
  }
}

/// 云端今日/本周专注统计。
class FocusStats {
  const FocusStats({required this.focusSeconds, required this.sessionCount});

  final int focusSeconds;
  final int sessionCount;

  /// 从统计接口 JSON 转换。
  factory FocusStats.fromJson(Map<String, dynamic> json) {
    return FocusStats(
      focusSeconds: int.tryParse(json['focus_seconds']?.toString() ?? '') ?? 0,
      sessionCount: int.tryParse(json['session_count']?.toString() ?? '') ?? 0,
    );
  }
}
