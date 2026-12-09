/// 基于真实校园数据生成“下一步问什么”的轻量规则。
///
/// 这里只组织问题和跳转，不调用模型、不修改任何业务数据。
/// 首页与问答空状态共用同一优先级，避免两个页面给出相互矛盾的建议。
library;

import '../../domain/models.dart';
import '../../domain/repositories.dart';

/// 一条可点击的下一步建议。
class AssistantNextAction {
  const AssistantNextAction({
    required this.id,
    required this.kind,
    required this.label,
    required this.question,
    this.targetId,
    this.todo,
    this.route,
    this.quickActions = const <String>[],
  });

  /// 稳定的建议标识，用于曝光去重；不包含用户正文。
  final String id;

  /// 建议类型，例如 ddl / notice / recording。
  final String kind;

  /// 关联资源 ID，仅在本地用于跳转和匿名化，不直接上报。
  final String? targetId;

  /// 待办类建议关联的真实 DDL；其他类型为空。
  final Ddl? todo;

  /// 界面上的短标题。
  final String label;

  /// 点击后发送给学委的完整问题。
  final String question;

  /// 可选的业务页面；为空时进入问答，否则直接核对原始记录。
  final String? route;

  /// 可直接执行的操作；当前待办支持 breakdown/focus/plan/complete。
  final List<String> quickActions;
}

/// 从待办、通知、录音和今日课程中选出最多三条下一步。
///
/// 优先级：已逾期/临近截止 → 待确认通知 → 待整理录音 → 今日课程 → 通用。
/// 所有时间判断只使用调用方传入的当前时间，便于测试。
List<AssistantNextAction> buildNextActions({
  required DateTime now,
  List<Ddl> todos = const <Ddl>[],
  List<Notice> pendingNotices = const <Notice>[],
  List<RecordingSummary> recordings = const <RecordingSummary>[],
  List<Minutes> minutes = const <Minutes>[],
  List<CourseSession> todaySessions = const <CourseSession>[],
  int limit = 3,
  Set<String> mutedKinds = const <String>{},
}) {
  if (limit <= 0) return const <AssistantNextAction>[];

  final pendingTodos = todos
      .where((todo) => todo.status == DdlStatus.pending)
      .toList();
  final urgent = [...pendingTodos]
    ..sort((a, b) {
      final aDue = a.dueAt;
      final bDue = b.dueAt;
      if (aDue == null && bDue == null) return 0;
      if (aDue == null) return 1;
      if (bDue == null) return -1;
      return aDue.compareTo(bDue);
    });

  final actions = <AssistantNextAction>[];

  if (urgent.isNotEmpty) {
    final todo = urgent.first;
    final overdue = todo.isOverdue(now);
    actions.add(
      AssistantNextAction(
        id: overdue ? 'ddl_overdue' : 'ddl_urgent',
        kind: 'ddl',
        targetId: todo.id,
        todo: todo,
        quickActions: const <String>['breakdown', 'focus', 'plan', 'complete'],
        label: overdue ? '有一项已经截止，看看怎么补救' : '先拆解最近的截止任务',
        question: overdue
            ? '「${todo.title}」已经过了截止时间。我现在该怎么补救？请只依据现有记录回答。'
            : '我准备先处理「${todo.title}」。帮我拆成现在就能开始的几步，并提醒我截止时间。',
        route: '/todos?ddl=${Uri.encodeComponent(todo.id)}',
      ),
    );
  }

  if (pendingNotices.isNotEmpty) {
    final notice = pendingNotices.first;
    final actionText = notice.fields
        .where((field) => field.kind == NoticeFieldKind.action)
        .map((field) => field.value?.trim() ?? '')
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    actions.add(
      AssistantNextAction(
        id: 'notice_pending',
        kind: 'notice',
        targetId: notice.id,
        label: '${pendingNotices.length} 条通知待核对',
        question: actionText.isEmpty
            ? '最近有哪些通知需要我确认？先帮我找出最该处理的一条，并给出原文依据。'
            : '请核对这条通知：$actionText。告诉我需要确认哪些事项，并引用通知原文。',
        route: '/notice/${Uri.encodeComponent(notice.id)}',
      ),
    );
  }

  final readyMinuteRecordingIds = minutes.map((item) => item.id).toSet();
  final pendingRecordings = recordings
      .where(
        (recording) =>
            recording.hasAudio &&
            !readyMinuteRecordingIds.contains(recording.id) &&
            recording.asrStatus != 'failed',
      )
      .toList();
  if (pendingRecordings.isNotEmpty) {
    final processing = pendingRecordings.any(
      (recording) =>
          recording.asrStatus == 'queued' ||
          recording.asrStatus == 'transcribing',
    );
    actions.add(
      AssistantNextAction(
        id: processing ? 'recording_processing' : 'recording_pending',
        kind: 'recording',
        label: processing ? '录音正在转写，完成后再整理纪要' : '有录音还没整理成纪要',
        question: '我有哪些课堂录音还没有生成纪要？按时间列一下，并告诉我下一步该处理哪条。',
        route: '/record/minutes',
      ),
    );
  }

  if (todaySessions.isNotEmpty) {
    actions.add(
      const AssistantNextAction(
        id: 'class_today',
        kind: 'class',
        label: '看看今天的课程安排',
        question: '我今天还有哪些课？按时间顺序说明教室和注意事项。',
        route: '/courses?view=week',
      ),
    );
  }

  actions.add(
    const AssistantNextAction(
      id: 'ddl_week',
      kind: 'ddl_week',
      label: '看看本周还有哪些作业',
      question: '这周还有哪些作业没交？按紧急程度排序，并给出对应的待办依据。',
      route: '/todos',
    ),
  );
  actions.add(
    const AssistantNextAction(
      id: 'general_priority',
      kind: 'general',
      label: '不知道先做什么',
      question: '结合我的待办、通知和课程，我现在最该先做什么？请给出理由。',
    ),
  );

  final visible = actions
      .where((action) => !mutedKinds.contains(action.kind))
      .toList(growable: false);
  // 所有具体类型都被减少时仍保留通用询问，避免首页没有下一步。
  if (visible.isEmpty) {
    return actions
        .where((action) => action.kind == 'general')
        .take(limit)
        .toList();
  }
  return visible.take(limit).toList(growable: false);
}
