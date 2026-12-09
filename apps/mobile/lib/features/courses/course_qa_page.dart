/// 课程课件问答页。
///
/// 与全局学委问答不同，这里只请求当前课程的 `/qa` 接口；
/// 每条回答都展示后端校验过的课件名称、页码和原文引用。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../data/remote/api_client.dart';
import '../../domain/material.dart';

/// 课程问答页
class CourseQaPage extends ConsumerStatefulWidget {
  const CourseQaPage({
    super.key,
    required this.courseId,
    required this.courseName,
  });

  final String courseId;
  final String courseName;

  @override
  ConsumerState<CourseQaPage> createState() => _CourseQaPageState();
}

class _CourseQaPageState extends ConsumerState<CourseQaPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_QaEntry> _entries = <_QaEntry>[];
  bool _sending = false;
  String? _error;

  static const List<String> _suggestions = <String>[
    '这门课的重点是什么？',
    '课件里有哪些公式或定义？',
    '老师布置了哪些作业？',
    '帮我解释一下第三章的核心概念',
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 发送问题并携带最近三轮历史；失败时保留输入便于重试。
  Future<void> _ask(String question) async {
    final text = question.trim();
    if (text.length < 2 || _sending) return;
    final history = <Map<String, String>>[];
    for (final entry in _entries) {
      if (entry.answer == null) continue;
      history.add(<String, String>{'role': 'user', 'content': entry.question});
      history.add(<String, String>{
        'role': 'assistant',
        'content': entry.answer!.answer,
      });
    }
    final recent = history.length > 6
        ? history.sublist(history.length - 6)
        : history;
    setState(() {
      _entries.add(_QaEntry(question: text));
      _sending = true;
      _error = null;
      _input.clear();
    });
    _scrollToBottom();
    try {
      final answer = await ref
          .read(materialRepositoryProvider)
          .ask(widget.courseId, question: text, history: recent);
      if (!mounted) return;
      setState(() => _entries.last = _QaEntry(question: text, answer: answer));
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _entries.removeLast();
        _error = apiErrorMessage(error);
        _input.text = text;
      });
    } finally {
      if (mounted) setState(() => _sending = false);
      _scrollToBottom();
    }
  }

  /// 等回答布局完成后滚动到底部
  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final materials =
        ref.watch(materialsProvider(widget.courseId)).value ?? const [];
    final ready = materials.where((item) => item.isReadyForQA).length;

    // 聊天页需要固定输入区 + 可滚动消息区，不能使用 Sliver 详情骨架，
    // 否则 Expanded 会处于无界高度并导致整页空白。
    return Scaffold(
      backgroundColor: c.paper,
      appBar: AppBar(
        backgroundColor: c.paper,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          tooltip: '返回',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: LineIcon(AppIcons.arrowLeft, color: c.ink),
        ),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('课件问答', style: AppText.cardTitle.copyWith(color: c.ink)),
            const SizedBox(height: 2),
            Text(
              '${widget.courseName} · $ready 份课件可问答',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption.copyWith(color: c.pencil),
            ),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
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
                  if (_entries.isEmpty) _buildWelcome(c, ready),
                  for (final entry in _entries) ...<Widget>[
                    _QuestionBubble(text: entry.question),
                    const SizedBox(height: Gap.md),
                    if (entry.answer == null)
                      const _ThinkingCard()
                    else
                      _AnswerCard(answer: entry.answer!),
                    const SizedBox(height: Gap.xl),
                  ],
                  if (_error != null)
                    AppCard(
                      child: Column(
                        children: <Widget>[
                          Text(
                            _error!,
                            style: AppText.bodySm.copyWith(color: c.red),
                          ),
                          const SizedBox(height: Gap.md),
                          SecondaryButton(
                            label: '重试',
                            onTap: () => _ask(_input.text),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            _Composer(controller: _input, sending: _sending, onSend: _ask),
          ],
        ),
      ),
    );
  }

  /// 空白态说明检索边界，并给出可直接点击的问题
  Widget _buildWelcome(XueweiColors c, int ready) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('针对课件提问', style: AppText.title.copyWith(color: c.ink)),
        const SizedBox(height: Gap.sm),
        Text(
          ready == 0 ? '暂无可问答的课件，请先上传并等待解析完成。' : '回答会附上课件名称、页码和原文依据。',
          style: AppText.bodySm.copyWith(color: c.pencil, height: 1.6),
        ),
        const SizedBox(height: Gap.xl),
        for (final question in _suggestions)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.sm),
            child: AppCard(
              onTap: ready == 0 ? null : () => _ask(question),
              padding: const EdgeInsets.all(Gap.lg),
              child: Row(
                children: <Widget>[
                  LineIcon(AppIcons.chat, size: 18, color: c.blue),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: Text(
                      question,
                      style: AppText.body.copyWith(color: c.inkSoft),
                    ),
                  ),
                  LineIcon(AppIcons.chevronRight, size: 16, color: c.pencil),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 一轮问答
class _QaEntry {
  const _QaEntry({required this.question, this.answer});

  final String question;
  final CourseQAAnswer? answer;
}

/// 用户问题气泡
class _QuestionBubble extends StatelessWidget {
  const _QuestionBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.md,
        ),
        decoration: BoxDecoration(color: c.blue, borderRadius: Radii.cardBr),
        child: Text(text, style: AppText.body.copyWith(color: c.onBlue)),
      ),
    );
  }
}

/// 等待模型返回时的真实加载状态
class _ThinkingCard extends StatelessWidget {
  const _ThinkingCard();

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Row(
      children: <Widget>[
        SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: c.blue),
        ),
        const SizedBox(width: Gap.md),
        Text('正在查找课件依据…', style: AppText.bodySm.copyWith(color: c.pencil)),
      ],
    );
  }
}

/// 回答与可展开的引用列表
class _AnswerCard extends StatelessWidget {
  const _AnswerCard({required this.answer});

  final CourseQAAnswer answer;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              LineIcon(AppIcons.sparkle, size: 16, color: c.blue),
              const SizedBox(width: Gap.sm),
              Text('学委', style: AppText.bodyStrong.copyWith(color: c.ink)),
            ],
          ),
          const SizedBox(height: Gap.md),
          Text(
            answer.answer,
            style: AppText.body.copyWith(color: c.ink, height: 1.65),
          ),
          if (answer.sources.isNotEmpty) ...<Widget>[
            const SizedBox(height: Gap.lg),
            Text(
              '课件依据 · ${answer.sources.length}',
              style: AppText.caption.copyWith(color: c.pencil),
            ),
            const SizedBox(height: Gap.sm),
            for (final source in answer.sources) _SourceTile(source: source),
          ] else ...<Widget>[
            const SizedBox(height: Gap.md),
            Text(
              '这条回答没有通过校验的课件引用，请对照原课件确认。',
              style: AppText.caption.copyWith(color: c.pencil),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单条引用：页码 + 原文，不伪造可点击跳转
class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.source});

  final CourseQASource source;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(Gap.md),
        decoration: BoxDecoration(
          color: c.paperSunken,
          borderRadius: Radii.controlBr,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              source.pageLabel,
              style: AppText.caption.copyWith(color: c.blue),
            ),
            if (source.quote.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                source.quote,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(color: c.pencil, height: 1.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 底部输入区
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool sending;
  final ValueChanged<String> onSend;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(Gap.page, Gap.sm, Gap.page, Gap.sm),
      decoration: BoxDecoration(
        color: c.paperElevated,
        border: Border(top: BorderSide(color: c.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: sending ? null : onSend,
                decoration: const InputDecoration(hintText: '输入关于课件的问题…'),
              ),
            ),
            const SizedBox(width: Gap.sm),
            IconButton(
              tooltip: '发送',
              onPressed: sending ? null : () => onSend(controller.text),
              icon: LineIcon(AppIcons.send, color: c.blue),
            ),
          ],
        ),
      ),
    );
  }
}
