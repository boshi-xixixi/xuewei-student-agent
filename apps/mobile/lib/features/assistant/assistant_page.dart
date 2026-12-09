/// 学委 AI 问答页。
///
/// 回答只基于后端实时读取的课表、待办、通知与纪要；
/// 页面不提供“自动执行”按钮，避免把建议误当成已完成的日程操作。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/brand_avatar.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../domain/assistant.dart';
import '../../domain/models.dart';
import '../../domain/repositories.dart';
import 'assistant_action_card.dart';
import 'learning_skills_panel.dart';
import 'next_actions.dart';

/// 问答页
class AssistantPage extends ConsumerStatefulWidget {
  const AssistantPage({super.key, this.initialQuestion, this.initialCourseId});

  /// 从课程详情等页面带入的首问；只自动发送一次。
  final String? initialQuestion;

  /// 从课程详情带入的课程上下文，同时用于普通问答和学习技能。
  final String? initialCourseId;

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends ConsumerState<AssistantPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  Timer? _happyMoodTimer;
  final List<_ChatEntry> _entries = <_ChatEntry>[];
  bool _sending = false;
  String? _error;
  bool _initialAsked = false;
  String? _conversationId;
  String? _courseId;
  bool _learningVisible = false;
  bool _answerJustCompleted = false;

  /// 问答页学委情绪：思考中认真，失败时担心，完成后短暂开心。
  XueweiMascotMood get _mascotMood {
    if (_sending) return XueweiMascotMood.thinking;
    if (_error != null) return XueweiMascotMood.concerned;
    if (_answerJustCompleted) return XueweiMascotMood.happy;
    return XueweiMascotMood.idle;
  }

  /// 首屏推荐由真实待办、通知和录音生成；数据未就绪时使用通用问题。
  List<AssistantNextAction> get _nextActions {
    final todos = ref.watch(ddlListProvider).value ?? const <Ddl>[];
    final pendingNotices =
        ref.watch(pendingNoticesProvider).value ?? const <Notice>[];
    final recordings =
        ref.watch(recordingsProvider).value ?? const <RecordingSummary>[];
    final minutes = ref.watch(minutesListProvider).value ?? const <Minutes>[];
    final sessions =
        ref.watch(todaySessionsProvider).value ?? const <CourseSession>[];
    return buildNextActions(
      now: DateTime.now(),
      todos: todos,
      pendingNotices: pendingNotices,
      recordings: recordings,
      minutes: minutes,
      todaySessions: sessions,
    );
  }

  @override
  void initState() {
    super.initState();
    _courseId = widget.initialCourseId;
    final question = widget.initialQuestion;
    if (question != null && question.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_initialAsked) {
          _initialAsked = true;
          _ask(question);
        }
      });
    }
  }

  @override
  void dispose() {
    _happyMoodTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 回答完成后展示两秒开心表情，再回到待机，避免一直保持同一情绪。
  void _showHappyMoment() {
    _happyMoodTimer?.cancel();
    setState(() => _answerJustCompleted = true);
    _happyMoodTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _answerJustCompleted = false);
    });
  }

  /// 打开历史会话；当前未发送的输入会保留在输入框中。
  Future<void> _openHistory() async {
    if (_sending) return;
    final selected = await showModalBottomSheet<AssistantConversation>(
      context: context,
      backgroundColor: XueweiColors.of(context).paperElevated,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => _ConversationSheet(
        currentConversationId: _conversationId,
        onDeleted: (id) {
          if (id == _conversationId) _newConversation();
        },
      ),
    );
    if (selected == null || !mounted) return;
    try {
      final repository = ref.read(assistantRepositoryProvider);
      final messages = await repository.conversationMessages(selected.id);
      if (!mounted) return;
      final restored = <_ChatEntry>[];
      for (var i = 0; i < messages.length; i++) {
        final message = messages[i];
        if (message.role != 'user') continue;
        final reply =
            i + 1 < messages.length && messages[i + 1].role == 'assistant'
            ? messages[i + 1]
            : null;
        restored.add(
          _ChatEntry(
            question: message.content,
            answer: reply == null
                ? null
                : AssistantAnswer(
                    answer: reply.content,
                    sources: reply.sources,
                    model: reply.model ?? '',
                    scope: '',
                    conversationId: selected.id,
                  ),
          ),
        );
      }
      setState(() {
        _entries
          ..clear()
          ..addAll(restored);
        _conversationId = selected.id;
        _courseId = selected.courseId;
        _error = null;
      });
      _scrollToBottom();
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  /// 开始一轮新问答，避免继续把问题追加到旧会话。
  void _newConversation() {
    if (_sending || (_entries.isEmpty && _conversationId == null)) return;
    setState(() {
      _entries.clear();
      _conversationId = null;
      _courseId = null;
      _error = null;
    });
  }

  /// 发送问题并保留最近对话；失败时保留用户问题，允许直接重试。
  Future<void> _ask(String question) async {
    final text = question.trim();
    if (text.isEmpty || _sending) return;
    // 已有服务端会话时由后端恢复最近上下文，避免本地与服务端历史重复发送。
    final history = _conversationId != null
        ? const <AssistantChatMessage>[]
        : _entries
              .where((entry) => entry.answer != null)
              .expand(
                (entry) => <AssistantChatMessage>[
                  AssistantChatMessage(role: 'user', content: entry.question),
                  AssistantChatMessage(
                    role: 'assistant',
                    content: entry.answer!.answer,
                  ),
                ],
              )
              .toList();
    _happyMoodTimer?.cancel();
    setState(() {
      _entries.add(_ChatEntry(question: text));
      _sending = true;
      _error = null;
      _answerJustCompleted = false;
      _input.clear();
    });
    _scrollToBottom();
    try {
      final answer = await ref
          .read(assistantRepositoryProvider)
          .ask(
            question: text,
            history: history,
            conversationId: _conversationId,
            courseId: _courseId,
          );
      if (!mounted) return;
      setState(() {
        _entries.last = _ChatEntry(question: text, answer: answer);
        _conversationId = answer.conversationId ?? _conversationId;
      });
      _showHappyMoment();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _entries.removeLast();
        _input.text = text;
      });
    } finally {
      if (mounted) setState(() => _sending = false);
      _scrollToBottom();
    }
  }

  /// 打开回答引用的原始记录；无法确定目标时留在问答并说明原因。
  Future<void> _openSource(AssistantSource source) async {
    if (source.type == 'ddl') {
      await context.push('/todos?ddl=${Uri.encodeComponent(source.id)}');
      return;
    }
    if (source.type == 'notice') {
      await context.push('/notice/${Uri.encodeComponent(source.id)}');
      return;
    }
    if (source.type == 'minutes') {
      final recordingId = source.recordingId;
      if (recordingId != null && recordingId.isNotEmpty) {
        await context.push('/record/minutes/$recordingId');
      } else {
        await context.push('/record/minutes');
      }
      return;
    }
    final courseId =
        source.courseId ?? (source.type == 'course' ? source.id : null);
    if (courseId == null || courseId.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂时找不到这门课，可以到课程列表里核对。')));
      }
      return;
    }
    final materialId = source.materialId;
    if (source.type == 'material' && materialId != null) {
      try {
        final materials = await ref.read(materialsProvider(courseId).future);
        final material = materials
            .where((item) => item.id == materialId)
            .firstOrNull;
        if (!mounted) return;
        if (material != null) {
          await context.push('/courses/$courseId/material', extra: material);
          return;
        }
      } on Object {
        // 列表加载失败时仍可进入课程页，不让来源点击变成无响应。
      }
    }
    if (!mounted) return;
    await context.push('/courses/$courseId');
  }

  /// 等消息卡片布局完成后滚动到最新回答。
  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: Motion.base,
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            _buildHeader(c),
            Expanded(
              child: ListView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(
                  Gap.page,
                  Gap.md,
                  Gap.page,
                  Gap.xl,
                ),
                children: <Widget>[
                  if (_learningVisible)
                    LearningSkillsPanel(
                      initialCourseId: _courseId,
                      onClose: () => setState(() => _learningVisible = false),
                      onCourseChanged: (courseId) {
                        if (_courseId != courseId) {
                          setState(() => _courseId = courseId);
                        }
                      },
                    )
                  else
                    _LearningSkillEntry(
                      courseId: _courseId,
                      onTap: () => setState(() => _learningVisible = true),
                    ),
                  if (_entries.isEmpty) _buildWelcome(c),
                  for (final entry in _entries) ...<Widget>[
                    _UserBubble(text: entry.question),
                    const SizedBox(height: Gap.md),
                    if (entry.answer == null)
                      const _ThinkingCard()
                    else
                      _AnswerCard(
                        answer: entry.answer!,
                        mood: _answerJustCompleted
                            ? XueweiMascotMood.happy
                            : XueweiMascotMood.idle,
                        onOpenSource: (source) => _openSource(source),
                        actionCards: AssistantActionCards(
                          ddlSourceIds: entry.answer!.sources
                              .where((source) => source.type == 'ddl')
                              .map((source) => source.id)
                              .toSet()
                              .toList(growable: false),
                        ),
                      ),
                    const SizedBox(height: Gap.xl),
                  ],
                  if (_error != null)
                    _ErrorCard(
                      message: _error!,
                      onRetry: () => _ask(_input.text),
                    ),
                ],
              ),
            ),
            _buildComposer(c),
          ],
        ),
      ),
    );
  }

  /// 顶部返回、标题与能力边界
  Widget _buildHeader(XueweiColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.md, Gap.sm, Gap.page, Gap.sm),
      child: Row(
        children: <Widget>[
          CircleIconButton(
            icon: AppIcons.arrowLeft,
            semanticLabel: '返回今日',
            onTap: () => context.pop(),
          ),
          const SizedBox(width: Gap.sm),
          XueweiAvatar(
            size: 38,
            label: '学',
            showRing: true,
            mood: _mascotMood,
            animated: true,
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('我在。可以问我课程、待办、通知或纪要。'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
          ),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('问问学委', style: AppText.cardTitle.copyWith(color: c.ink)),
                const SizedBox(height: 2),
                Text(
                  '基于你的课表、待办和通知回答',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: '新问答',
            child: CircleIconButton(
              icon: AppIcons.plus,
              onTap: _conversationId == null && _entries.isEmpty
                  ? null
                  : _newConversation,
            ),
          ),
          const SizedBox(width: 2),
          Semantics(
            button: true,
            label: '历史问答',
            child: CircleIconButton(
              icon: AppIcons.history,
              onTap: _openHistory,
            ),
          ),
        ],
      ),
    );
  }

  /// 空白对话状态：说明能做什么，并给出真实可问的例子
  Widget _buildWelcome(XueweiColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: Gap.xl),
        Text('有什么可以帮你？', style: AppText.title.copyWith(color: c.ink)),
        const SizedBox(height: Gap.sm),
        Text(
          '可以问课程、作业、通知和课堂纪要。',
          style: AppText.bodySm.copyWith(color: c.pencil, height: 1.6),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.sm),
          child: Text(
            '现在可以这样开始',
            style: AppText.label.copyWith(color: c.pencil),
          ),
        ),
        for (final action in _nextActions)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.sm),
            child: Pressable(
              onTap: () => _ask(action.question),
              borderRadius: Radii.cardBr,
              child: AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.lg,
                  vertical: Gap.md,
                ),
                child: Row(
                  children: <Widget>[
                    LineIcon(AppIcons.sparkle, size: 18, color: c.blue),
                    const SizedBox(width: Gap.md),
                    Expanded(
                      child: Text(
                        action.label,
                        style: AppText.body.copyWith(color: c.inkSoft),
                      ),
                    ),
                    LineIcon(
                      AppIcons.arrowRight,
                      size: 16,
                      color: c.pencilFaint,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 底部输入区；键盘弹出时跟随上移
  Widget _buildComposer(XueweiColors c) {
    return Container(
      // Scaffold 已随键盘 resize，这里不再重复消费 viewInsets。
      padding: const EdgeInsets.fromLTRB(Gap.page, Gap.sm, Gap.page, Gap.sm),
      decoration: BoxDecoration(
        color: c.paperElevated,
        border: Border(top: BorderSide(color: c.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: _ask,
                style: AppText.body.copyWith(color: c.ink),
                decoration: InputDecoration(
                  hintText: '输入你的问题…',
                  hintStyle: AppText.body.copyWith(color: c.pencilFaint),
                  filled: true,
                  fillColor: c.paperSunken,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: Gap.lg,
                    vertical: Gap.md,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: Radii.pillBr,
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: Gap.sm),
            Pressable(
              onTap: _sending ? null : () => _ask(_input.text),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: _sending ? c.pencilFaint : c.blue,
                  shape: BoxShape.circle,
                ),
                child: _sending
                    ? Padding(
                        padding: const EdgeInsets.all(14),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.onBlue,
                        ),
                      )
                    : LineIcon(AppIcons.send, color: c.onBlue, size: 22),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 欢迎区上方的学习技能入口；展开后才加载课程列表，避免影响普通问答首屏。
class _LearningSkillEntry extends StatelessWidget {
  const _LearningSkillEntry({required this.courseId, required this.onTap});

  final String? courseId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: Pressable(
        key: const ValueKey<String>('open-learning-skills'),
        onTap: onTap,
        borderRadius: Radii.cardBr,
        child: AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: Gap.lg,
            vertical: Gap.md,
          ),
          child: Row(
            children: <Widget>[
              LineIcon(AppIcons.layers, size: 20, color: c.blue),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '课件学习技能',
                      style: AppText.bodyStrong.copyWith(color: c.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      courseId == null || courseId!.isEmpty
                          ? '课件自测 · 费曼讲解，依据已解析课件练习'
                          : '已带入课程 · 课件自测 · 费曼讲解',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(color: c.pencil),
                    ),
                  ],
                ),
              ),
              LineIcon(AppIcons.chevronRight, size: 16, color: c.pencilFaint),
            ],
          ),
        ),
      ),
    );
  }
}

/// 历史会话列表面板；删除操作需要二次确认，避免误删长期问答记录。
class _ConversationSheet extends ConsumerStatefulWidget {
  const _ConversationSheet({this.currentConversationId, this.onDeleted});

  /// 当前打开的会话，用于列表中标记。
  final String? currentConversationId;

  /// 删除当前会话后通知上层清空对话状态。
  final ValueChanged<String>? onDeleted;

  @override
  ConsumerState<_ConversationSheet> createState() => _ConversationSheetState();
}

class _ConversationSheetState extends ConsumerState<_ConversationSheet> {
  late Future<List<AssistantConversation>> _conversations;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 重新读取会话列表。
  void _load() {
    _conversations = ref
        .read(assistantRepositoryProvider)
        .conversations(limit: 30);
  }

  /// 删除会话后刷新列表；失败时保留原列表并提示真实错误。
  Future<void> _delete(AssistantConversation conversation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这段问答？'),
        content: const Text('删除后不能恢复，待办、通知和课件不会受影响。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref
          .read(assistantRepositoryProvider)
          .deleteConversation(conversation.id);
      if (!mounted) return;
      widget.onDeleted?.call(conversation.id);
      setState(_load);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('没有删掉：$error')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      child: SizedBox(
        height: maxHeight,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Gap.page,
                Gap.md,
                Gap.md,
                Gap.sm,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '历史问答',
                      style: AppText.cardTitle.copyWith(color: c.ink),
                    ),
                  ),
                  CircleIconButton(
                    icon: AppIcons.x,
                    semanticLabel: '关闭历史问答',
                    onTap: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.hairline),
            Expanded(
              child: FutureBuilder<List<AssistantConversation>>(
                future: _conversations,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Padding(
                      padding: const EdgeInsets.all(Gap.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text('暂时没读到历史问答', style: AppText.body),
                          const SizedBox(height: Gap.sm),
                          SecondaryButton(
                            label: '重新加载',
                            onTap: () => setState(_load),
                          ),
                        ],
                      ),
                    );
                  }
                  final items =
                      snapshot.data ?? const <AssistantConversation>[];
                  if (items.isEmpty) {
                    return Center(
                      child: Text(
                        '还没有历史问答，先问点什么吧。',
                        style: AppText.bodySm.copyWith(color: c.pencil),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(Gap.page),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: Gap.sm),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return Pressable(
                        onTap: () => Navigator.pop(context, item),
                        borderRadius: Radii.cardBr,
                        child: AppCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Gap.lg,
                            vertical: Gap.sm,
                          ),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      item.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.body.copyWith(
                                        color: c.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      item.id == widget.currentConversationId
                                          ? '当前会话 · ${_historyTime(item.updatedAt)}'
                                          : _historyTime(item.updatedAt),
                                      style: AppText.caption.copyWith(
                                        color:
                                            item.id ==
                                                widget.currentConversationId
                                            ? c.blue
                                            : c.pencil,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '删除这段问答',
                                icon: LineIcon(
                                  AppIcons.trash,
                                  size: 18,
                                  color: c.pencil,
                                ),
                                onPressed: () => _delete(item),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 用简单的相对日期描述更新时间，避免展示难以扫读的完整时间戳。
  String _historyTime(DateTime time) {
    final local = time.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(local.year, local.month, local.day);
    if (date == today) {
      return '今天 ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    }
    if (date == today.subtract(const Duration(days: 1))) return '昨天';
    return '${local.month} 月 ${local.day} 日';
  }
}

/// 一轮问答的界面状态
class _ChatEntry {
  const _ChatEntry({required this.question, this.answer});

  final String question;
  final AssistantAnswer? answer;
}

/// 用户消息气泡
class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 760),
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.md,
        ),
        decoration: BoxDecoration(
          color: c.blue,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
            bottomLeft: Radius.circular(20),
            bottomRight: Radius.circular(6),
          ),
        ),
        child: Text(
          text,
          style: AppText.body.copyWith(color: c.onBlue, height: 1.5),
        ),
      ),
    );
  }
}

/// 模型等待状态，不展示伪造的回答内容
class _ThinkingCard extends StatelessWidget {
  const _ThinkingCard();

  /// 等待回答时只保留轻微呼吸，不让小头像和加载圈同时晃动。
  static const _mood = XueweiMascotMood.thinking;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Row(
      children: <Widget>[
        const XueweiAvatar(size: 30, label: '学', mood: _mood),
        const SizedBox(width: Gap.sm),
        AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: Gap.lg,
            vertical: Gap.md,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: c.blue),
              ),
              const SizedBox(width: Gap.md),
              Text('正在查询…', style: AppText.bodySm.copyWith(color: c.pencil)),
            ],
          ),
        ),
      ],
    );
  }
}

/// AI 回答及可点击的来源列表
class _AnswerCard extends StatelessWidget {
  const _AnswerCard({
    required this.answer,
    required this.onOpenSource,
    this.actionCards = const SizedBox.shrink(),
    this.mood = XueweiMascotMood.idle,
  });

  final AssistantAnswer answer;
  final ValueChanged<AssistantSource> onOpenSource;

  /// 基于已校验 DDL 来源生成的操作卡；无来源时为空。
  final Widget actionCards;
  final XueweiMascotMood mood;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        XueweiAvatar(size: 30, label: '学', mood: mood),
        const SizedBox(width: Gap.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AppCard(
                padding: const EdgeInsets.all(Gap.lg),
                child: Text(
                  answer.answer,
                  style: AppText.body.copyWith(color: c.ink, height: 1.7),
                ),
              ),
              if (answer.sources.isNotEmpty) ...<Widget>[
                const SizedBox(height: Gap.sm),
                Padding(
                  padding: const EdgeInsets.only(left: Gap.xs),
                  child: Text(
                    '我看到的依据',
                    style: AppText.label.copyWith(color: c.pencil),
                  ),
                ),
                const SizedBox(height: Gap.xs),
                for (final source in answer.sources)
                  Semantics(
                    button: true,
                    label: '查看${source.typeLabel}原文：${source.title}',
                    child: Pressable(
                      onTap: () => onOpenSource(source),
                      borderRadius: Radii.controlBr,
                      child: Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: Gap.md,
                          vertical: Gap.sm,
                        ),
                        decoration: BoxDecoration(
                          color: c.paperSunken.withValues(alpha: 0.65),
                          borderRadius: Radii.controlBr,
                        ),
                        child: Row(
                          children: <Widget>[
                            AppTag(source.typeLabel, tone: TagTone.neutral),
                            const SizedBox(width: Gap.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    source.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.caption.copyWith(
                                      color: c.inkSoft,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if ((source.quote ?? '')
                                      .trim()
                                      .isNotEmpty) ...<Widget>[
                                    const SizedBox(height: 2),
                                    Text(
                                      source.quote!.trim(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.caption.copyWith(
                                        color: c.pencil,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: Gap.xs),
                            LineIcon(
                              AppIcons.chevronRight,
                              size: 14,
                              color: c.pencilFaint,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
              actionCards,
            ],
          ),
        ),
      ],
    );
  }
}

/// 请求失败与重试
class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      borderColor: c.red.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('刚刚没答上来', style: AppText.cardTitle.copyWith(color: c.ink)),
          const SizedBox(height: Gap.xs),
          Text(message, style: AppText.bodySm.copyWith(color: c.pencil)),
          const SizedBox(height: Gap.md),
          SecondaryButton(label: '再试一次', onTap: onRetry),
        ],
      ),
    );
  }
}
