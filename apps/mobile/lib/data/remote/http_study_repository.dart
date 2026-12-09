/// 考试、成绩与专注的 HTTP 数据仓库。
library;

import '../../domain/study_records.dart';
import 'api_client.dart';

/// 学业记录仓库；所有方法都要求登录，由后端按当前用户隔离。
abstract interface class StudyRecordRepository {
  /// 获取考试列表；默认只返回已确认安排。
  Future<List<ExamRecord>> exams({String? courseId});

  /// 创建考试。
  Future<ExamRecord> createExam({
    required String courseId,
    required String title,
    required DateTime startAt,
    String? location,
    String? seat,
    String? scopeText,
  });

  /// 修改考试状态，例如标记完成或取消。
  Future<ExamRecord> updateExamStatus(String id, String status);

  /// 删除考试。
  Future<void> deleteExam(String id);

  /// 获取成绩列表。
  Future<List<GradeRecord>> grades();

  /// 获取按 5 分制规则计算的成绩汇总。
  Future<GradeSummary> gradeSummary();

  /// 录入百分制成绩与学分。
  Future<GradeRecord> createGrade({
    required String courseId,
    required double score,
    required double credits,
    String gradeType = 'final',
  });

  /// 删除一条成绩记录。
  Future<void> deleteGrade(String id);

  /// 获取 DDL 下的全部子任务。
  Future<List<SubtaskRecord>> subtasks(String ddlId);

  /// 手动新增子任务。
  Future<SubtaskRecord> createSubtask(
    String ddlId, {
    required String title,
    int? estimatedMinutes,
  });

  /// 修改子任务标题、预计耗时或状态。
  Future<SubtaskRecord> updateSubtask(
    String id, {
    String? title,
    int? estimatedMinutes,
    String? status,
  });

  /// 删除子任务。
  Future<void> deleteSubtask(String id);

  /// 请求 AI 拆解候选；不会写入正式子任务。
  Future<List<TaskCandidate>> aiTaskCandidates(String ddlId);

  /// 确认并批量写入用户勾选的 AI 候选。
  Future<List<SubtaskRecord>> confirmTaskCandidates(
    String ddlId,
    List<TaskCandidate> candidates,
  );

  /// 从本人纪要生成 AI 复习卡候选；[minuteId] 是纪要自身 ID。
  Future<List<ReviewCandidate>> aiReviewCandidates(String minuteId);

  /// 保存单张用户确认的 AI 复习候选，并保留真实纪要来源。
  Future<ReviewCard> createReviewFromCandidate({
    required String minuteId,
    required String courseId,
    required ReviewCandidate candidate,
  });

  /// 生成今晚任务排序建议；只计算，不自动创建计划。
  Future<TonightSuggestion> tonight({int availableMinutes = 120});

  /// 获取指定日期的学习计划；为空时由后端返回最近计划。
  Future<List<StudyPlan>> plans({String? planDate});

  /// 从勾选的今晚建议创建草稿计划。
  Future<StudyPlan> createPlan({
    required String planDate,
    required int availableMinutes,
    required List<PlanItemDraft> items,
  });

  /// 获取单条计划及有序条目。
  Future<StudyPlan> getPlan(String id);

  /// 明确确认计划，确认后才是正式安排。
  Future<StudyPlan> confirmPlan(String id);

  /// 更新计划项状态；不会自动完成关联 DDL。
  Future<StudyPlanItem> updatePlanItem(
    String planId,
    String itemId, {
    required String status,
  });

  /// 获取今日到期复习卡及总数。
  Future<ReviewQueue> reviewQueue({String? courseId});

  /// 手动创建复习卡；默认确认并进入后续复习安排。
  Future<ReviewCard> createReviewCard({
    required String question,
    required String answer,
    String? courseId,
    List<String> knowledgePoints = const <String>[],
  });

  /// 提交复习评分；同一客户端请求 ID 重试不重复计算。
  Future<void> submitReview(
    String cardId, {
    required int rating,
    required String clientReviewId,
    int? timeSpentSec,
  });

  /// 创建云端专注会话。
  Future<FocusSessionRecord> startFocus({
    required String clientSessionId,
    required int plannedMinutes,
    required DateTime startedAt,
    String? ddlId,
    String? subtaskId,
    String? planItemId,
  });

  /// 暂停云端专注。
  Future<FocusSessionRecord> pauseFocus(String id, DateTime at);

  /// 恢复云端专注。
  Future<FocusSessionRecord> resumeFocus(String id, DateTime at);

  /// 结束云端专注。
  Future<FocusSessionRecord> endFocus(String id, DateTime at, {bool abandoned});

  /// 获取今日专注统计。
  Future<FocusStats> todayFocusStats();
}

/// 真实后端实现；时间统一转换为 UTC ISO8601，满足带时区要求。
class HttpStudyRecordRepository implements StudyRecordRepository {
  HttpStudyRecordRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<ExamRecord>> exams({String? courseId}) async {
    final list = await _api.get<List<dynamic>>(
      '/exams',
      query: <String, dynamic>{'status': 'all', 'course_id': ?courseId},
    );
    return list
        .whereType<Map>()
        .map((item) => ExamRecord.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  @override
  Future<ExamRecord> createExam({
    required String courseId,
    required String title,
    required DateTime startAt,
    String? location,
    String? seat,
    String? scopeText,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/exams',
      data: <String, dynamic>{
        'course_id': courseId,
        'title': title,
        'start_at': startAt.toUtc().toIso8601String(),
        if (location != null && location.trim().isNotEmpty)
          'location': location.trim(),
        if (seat != null && seat.trim().isNotEmpty) 'seat': seat.trim(),
        if (scopeText != null && scopeText.trim().isNotEmpty)
          'scope_text': scopeText.trim(),
        'source': 'manual',
        'confirmation_status': 'confirmed',
      },
    );
    return ExamRecord.fromJson(json);
  }

  @override
  Future<ExamRecord> updateExamStatus(String id, String status) async {
    final json = await _api.patch<Map<String, dynamic>>(
      '/exams/$id',
      data: <String, dynamic>{'status': status},
    );
    return ExamRecord.fromJson(json);
  }

  @override
  Future<void> deleteExam(String id) => _api.delete<void>('/exams/$id');

  @override
  Future<List<GradeRecord>> grades() async {
    final list = await _api.get<List<dynamic>>('/grades');
    return list
        .whereType<Map>()
        .map((item) => GradeRecord.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  @override
  Future<GradeSummary> gradeSummary() async {
    final json = await _api.get<Map<String, dynamic>>(
      '/grades/summary',
      query: <String, dynamic>{'scale': 5.0},
    );
    return GradeSummary.fromJson(json);
  }

  @override
  Future<GradeRecord> createGrade({
    required String courseId,
    required double score,
    required double credits,
    String gradeType = 'final',
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/grades',
      data: <String, dynamic>{
        'course_id': courseId,
        'score': score,
        'credits': credits,
        'grade_type': gradeType,
      },
    );
    return GradeRecord.fromJson(json);
  }

  @override
  Future<void> deleteGrade(String id) => _api.delete<void>('/grades/$id');

  @override
  Future<List<SubtaskRecord>> subtasks(String ddlId) async {
    final list = await _api.get<List<dynamic>>('/ddls/$ddlId/subtasks');
    return list
        .whereType<Map>()
        .map((item) => SubtaskRecord.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  @override
  Future<SubtaskRecord> createSubtask(
    String ddlId, {
    required String title,
    int? estimatedMinutes,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/ddls/$ddlId/subtasks',
      data: <String, dynamic>{
        'title': title.trim(),
        'estimated_minutes': ?estimatedMinutes,
      },
    );
    return SubtaskRecord.fromJson(json);
  }

  @override
  Future<SubtaskRecord> updateSubtask(
    String id, {
    String? title,
    int? estimatedMinutes,
    String? status,
  }) async {
    final json = await _api.patch<Map<String, dynamic>>(
      '/subtasks/$id',
      data: <String, dynamic>{
        'title': ?title?.trim(),
        'estimated_minutes': ?estimatedMinutes,
        'status': ?status,
      },
    );
    return SubtaskRecord.fromJson(json);
  }

  @override
  Future<void> deleteSubtask(String id) => _api.delete<void>('/subtasks/$id');

  @override
  Future<List<TaskCandidate>> aiTaskCandidates(String ddlId) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/ddls/$ddlId/subtasks/ai-candidates',
      data: <String, dynamic>{'max_items': 5, 'use_course_context': true},
    );
    return (json['candidates'] as List? ?? const <Object>[])
        .whereType<Map>()
        .map((item) => TaskCandidate.fromJson(Map<String, dynamic>.from(item)))
        .where((candidate) => candidate.title.isNotEmpty)
        .toList();
  }

  @override
  Future<List<SubtaskRecord>> confirmTaskCandidates(
    String ddlId,
    List<TaskCandidate> candidates,
  ) async {
    final list = await _api.post<List<dynamic>>(
      '/ddls/$ddlId/subtasks/confirm-candidates',
      data: <String, dynamic>{
        'candidates': [for (final candidate in candidates) candidate.toJson()],
      },
    );
    return list
        .whereType<Map>()
        .map((item) => SubtaskRecord.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  @override
  Future<List<ReviewCandidate>> aiReviewCandidates(String minuteId) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/review/cards/candidates?source_type=minute&source_id=$minuteId&max_items=5',
    );
    return (json['candidates'] as List? ?? const <Object>[])
        .whereType<Map>()
        .map(
          (item) => ReviewCandidate.fromJson(Map<String, dynamic>.from(item)),
        )
        .where((candidate) => candidate.question.isNotEmpty)
        .toList();
  }

  @override
  Future<ReviewCard> createReviewFromCandidate({
    required String minuteId,
    required String courseId,
    required ReviewCandidate candidate,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/review/cards',
      data: <String, dynamic>{
        'course_id': courseId,
        'question': candidate.question,
        'answer': candidate.answer,
        'evidence': candidate.evidence,
        'page_start': ?candidate.pageStart,
        'page_end': ?candidate.pageEnd,
        'source_type': 'minute',
        'source_id': minuteId,
        'status': 'confirmed',
      },
    );
    return ReviewCard.fromJson(json);
  }

  @override
  Future<TonightSuggestion> tonight({int availableMinutes = 120}) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/study/tonight',
      data: <String, dynamic>{
        'available_minutes': availableMinutes,
        'limit': 8,
        'at': DateTime.now().toUtc().toIso8601String(),
      },
    );
    return TonightSuggestion.fromJson(json);
  }

  @override
  Future<List<StudyPlan>> plans({String? planDate}) async {
    final list = await _api.get<List<dynamic>>(
      '/study/plans',
      query: <String, dynamic>{'limit': 10, 'plan_date': ?planDate},
    );
    return list
        .whereType<Map>()
        .map((item) => StudyPlan.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  @override
  Future<StudyPlan> createPlan({
    required String planDate,
    required int availableMinutes,
    required List<PlanItemDraft> items,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/study/plans',
      data: <String, dynamic>{
        'plan_date': planDate,
        'title': '今晚学习计划',
        'available_minutes': availableMinutes,
        'items': <Map<String, dynamic>>[
          for (final item in items)
            <String, dynamic>{
              'title': item.title,
              'estimated_minutes': item.estimatedMinutes,
              'ddl_id': ?item.ddlId,
              'subtask_id': ?item.subtaskId,
            },
        ],
      },
    );
    return StudyPlan.fromJson(json);
  }

  @override
  Future<StudyPlan> getPlan(String id) async {
    final json = await _api.get<Map<String, dynamic>>('/study/plans/$id');
    return StudyPlan.fromJson(json);
  }

  @override
  Future<StudyPlan> confirmPlan(String id) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/study/plans/$id/confirm',
    );
    return StudyPlan.fromJson(json);
  }

  @override
  Future<StudyPlanItem> updatePlanItem(
    String planId,
    String itemId, {
    required String status,
  }) async {
    final json = await _api.patch<Map<String, dynamic>>(
      '/study/plans/$planId/items/$itemId',
      data: <String, dynamic>{'status': status},
    );
    return StudyPlanItem.fromJson(json);
  }

  @override
  Future<ReviewQueue> reviewQueue({String? courseId}) async {
    if (courseId != null) {
      final list = await _api.get<List<dynamic>>(
        '/review/cards',
        query: <String, dynamic>{
          'course_id': courseId,
          'status': 'confirmed',
          'due_only': true,
          'limit': 200,
        },
      );
      final cards = list
          .whereType<Map>()
          .map((item) => ReviewCard.fromJson(Map<String, dynamic>.from(item)))
          .toList();
      return ReviewQueue(items: cards, totalDue: cards.length);
    }
    final json = await _api.get<Map<String, dynamic>>(
      '/review/queue/today',
      query: <String, dynamic>{'limit': 200},
    );
    return ReviewQueue.fromJson(json);
  }

  @override
  Future<ReviewCard> createReviewCard({
    required String question,
    required String answer,
    String? courseId,
    List<String> knowledgePoints = const <String>[],
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/review/cards',
      data: <String, dynamic>{
        'question': question.trim(),
        'answer': answer.trim(),
        'course_id': ?courseId,
        'knowledge_points': knowledgePoints,
        'source_type': 'manual',
        'status': 'confirmed',
      },
    );
    return ReviewCard.fromJson(json);
  }

  @override
  Future<void> submitReview(
    String cardId, {
    required int rating,
    required String clientReviewId,
    int? timeSpentSec,
  }) async {
    await _api.post<Map<String, dynamic>>(
      '/review/cards/$cardId/reviews',
      data: <String, dynamic>{
        'rating': rating,
        'client_review_id': clientReviewId,
        'reviewed_at': DateTime.now().toUtc().toIso8601String(),
        'time_spent_sec': ?timeSpentSec,
      },
    );
  }

  @override
  Future<FocusSessionRecord> startFocus({
    required String clientSessionId,
    required int plannedMinutes,
    required DateTime startedAt,
    String? ddlId,
    String? subtaskId,
    String? planItemId,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/focus/sessions',
      data: <String, dynamic>{
        'client_session_id': clientSessionId,
        'planned_minutes': plannedMinutes,
        'started_at': startedAt.toUtc().toIso8601String(),
        'ddl_id': ?ddlId,
        'subtask_id': ?subtaskId,
        'plan_item_id': ?planItemId,
      },
    );
    return FocusSessionRecord.fromJson(json);
  }

  @override
  Future<FocusSessionRecord> pauseFocus(String id, DateTime at) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/focus/sessions/$id/pause',
      data: <String, dynamic>{'at': at.toUtc().toIso8601String()},
    );
    return FocusSessionRecord.fromJson(json);
  }

  @override
  Future<FocusSessionRecord> resumeFocus(String id, DateTime at) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/focus/sessions/$id/resume',
      data: <String, dynamic>{'at': at.toUtc().toIso8601String()},
    );
    return FocusSessionRecord.fromJson(json);
  }

  @override
  Future<FocusSessionRecord> endFocus(
    String id,
    DateTime at, {
    bool abandoned = false,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/focus/sessions/$id/end',
      data: <String, dynamic>{
        'at': at.toUtc().toIso8601String(),
        'abandoned': abandoned,
      },
    );
    return FocusSessionRecord.fromJson(json);
  }

  @override
  Future<FocusStats> todayFocusStats() async {
    final json = await _api.get<Map<String, dynamic>>(
      '/focus/stats',
      query: <String, dynamic>{'period': 'today'},
    );
    return FocusStats.fromJson(json);
  }
}
