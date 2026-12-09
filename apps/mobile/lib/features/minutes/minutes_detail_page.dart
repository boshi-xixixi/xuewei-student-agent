/// 学委 · 纪要详情
///
/// 所有 AI 输出必须可回溯：重点带原文依据，待办带原句。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:open_filex/open_filex.dart';

import '../../core/files/file_share.dart';
import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/recording_temp_files.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../domain/models.dart';
import '../record/recording_consent.dart';
import '../review/review_candidates_sheet.dart';

/// 纪要详情
class MinutesDetailPage extends ConsumerWidget {
  const MinutesDetailPage({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final minutes = ref.watch(minutesDetailProvider(id));
    final courseMap = ref.watch(courseMapProvider).value ?? const {};

    return minutes.when(
      data: (m) {
        final course = courseMap[m.courseId];
        return DetailScaffold(
          title: m.topic,
          subtitle: '${course?.name ?? '课程'} · ${m.durationLabel}',
          actions: <Widget>[
            IconButton(
              tooltip: '分享纪要文字',
              onPressed: () => _shareText(context, m),
              icon: LineIcon(
                AppIcons.share,
                color: XueweiColors.of(context).ink,
              ),
            ),
            CircleIconButton(
              icon: AppIcons.more,
              size: 36,
              border: XueweiColors.of(context).hairlineStrong,
              semanticLabel: '更多操作',
              onTap: () => _showActions(context, ref, m),
            ),
          ],
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _KeywordsRow(keywords: m.keywords),
              const SizedBox(height: Gap.lg),
              SecondaryButton(
                label: '生成 AI 复习卡',
                icon: AppIcons.book,
                onTap: () => _openReviewCandidates(context, ref, m),
              ),
              const SizedBox(height: Gap.xxl),

              _Block(
                title: '知识点',
                icon: AppIcons.layers,
                count: m.keyPoints.length,
                children: <Widget>[
                  for (var i = 0; i < m.keyPoints.length; i++)
                    FadeUpIn(
                      index: i,
                      child: _BulletRow(text: m.keyPoints[i]),
                    ),
                ],
              ),
              const SizedBox(height: Gap.xxl),

              if (m.emphasis.isNotEmpty) ...<Widget>[
                _Block(
                  title: '课堂重点',
                  icon: AppIcons.sparkle,
                  count: m.emphasis.length,
                  children: <Widget>[
                    for (var i = 0; i < m.emphasis.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.md),
                        child: FadeUpIn(
                          index: i,
                          child: _EmphasisCard(point: m.emphasis[i]),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: Gap.xxl),
              ],

              if (m.todos.isNotEmpty) ...<Widget>[
                _Block(
                  title: '作业与待办',
                  icon: AppIcons.circleCheck,
                  count: m.todos.length,
                  children: <Widget>[
                    for (var i = 0; i < m.todos.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.md),
                        child: FadeUpIn(
                          index: i,
                          child: _TodoRow(
                            minutesId: m.id,
                            todoIndex: i,
                            todo: m.todos[i],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: Gap.xxl),
              ],

              if (m.transcript.isNotEmpty) ...<Widget>[
                _Block(
                  title: '课堂原文',
                  icon: AppIcons.waveform,
                  count: m.transcript.length,
                  children: <Widget>[
                    for (var i = 0; i < m.transcript.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.sm),
                        child: FadeUpIn(
                          index: i,
                          child: _TranscriptRow(segment: m.transcript[i]),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
      loading: () => const DetailScaffold(
        title: '纪要',
        body: Padding(
          padding: EdgeInsets.symmetric(horizontal: Gap.page),
          child: Skeleton(
            child: SkeletonBox(height: 360, radius: Radii.cardBr),
          ),
        ),
      ),
      error: (e, _) => DetailScaffold(
        title: '纪要',
        body: EmptyState(
          icon: AppIcons.circleAlert,
          title: '加载失败',
          description: apiErrorMessage(e),
          actionLabel: '重试',
          onAction: () => ref.invalidate(minutesDetailProvider(id)),
        ),
      ),
    );
  }

  /// 打开 AI 复习候选；旧数据缺少 minuteId 时明确提示重新同步，不发错误请求。
  Future<void> _openReviewCandidates(
    BuildContext context,
    WidgetRef ref,
    Minutes minutes,
  ) async {
    final minuteId = minutes.minuteId;
    if (minuteId == null || minuteId.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('纪要来源 ID 尚未同步，请下拉刷新后再试')));
      ref.invalidate(minutesDetailProvider(minutes.id));
      return;
    }
    final savedCount = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          ReviewCandidatesSheet(minuteId: minuteId, courseId: minutes.courseId),
    );
    if (savedCount != null && savedCount > 0 && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已保存 $savedCount 张复习卡，可在“今日复习”查看')),
      );
    }
  }

  /// 分享纪要与课堂原文文字；不包含录音文件。
  Future<void> _shareText(BuildContext context, Minutes minutes) async {
    final confirmed = await confirmFileShare(
      context,
      title: '分享纪要',
      fileName: minutes.topic,
      containsRecording: false,
    );
    if (!confirmed || !context.mounted) return;
    await shareText(
      context,
      text: _minutesAsPlainText(minutes),
      title: minutes.topic,
    );
  }

  /// 下载录音原音并调起系统分享；分享前明确告知可能包含他人声音。
  Future<void> _shareAudio(
    BuildContext context,
    WidgetRef ref,
    Minutes minutes,
  ) async {
    final confirmed = await confirmFileShare(
      context,
      title: '分享录音原音',
      fileName: '${minutes.topic}.wav',
      containsRecording: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final path = await ref
          .read(recordingRepositoryProvider)
          .downloadAudioAs(minutes.id, '${minutes.topic}.wav');
      if (!context.mounted) return;
      await shareLocalFile(
        context,
        path: path,
        fileName: '${minutes.topic}.wav',
        mimeType: 'audio/wav',
        text: '课堂录音：${minutes.topic}',
      );
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('录音准备失败：${apiErrorMessage(error)}')),
        );
      }
    }
  }

  /// 展开真实可用的纪要操作：复制全文或删除录音。PDF 导出尚未实现，不提供假入口。
  void _showActions(BuildContext context, WidgetRef ref, Minutes minutes) {
    final c = XueweiColors.of(context);

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.xl, Gap.md, Gap.xl, Gap.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ListTile(
                leading: LineIcon(AppIcons.doc, color: c.ink),
                title: Text(
                  '复制纪要与原文',
                  style: AppText.bodyStrong.copyWith(color: c.ink),
                ),
                onTap: () async {
                  await Clipboard.setData(
                    ClipboardData(text: _minutesAsPlainText(minutes)),
                  );
                  if (!sheetContext.mounted) return;
                  Navigator.of(sheetContext).pop();
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('纪要和课堂原文已复制')));
                },
              ),
              ListTile(
                leading: LineIcon(AppIcons.share, color: c.blue),
                title: Text(
                  '分享录音原音',
                  style: AppText.bodyStrong.copyWith(color: c.ink),
                ),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await _shareAudio(context, ref, minutes);
                },
              ),
              ListTile(
                leading: LineIcon(AppIcons.play, color: c.blue),
                title: Text(
                  '播放这节课的录音原音',
                  style: AppText.bodyStrong.copyWith(color: c.ink),
                ),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  try {
                    final path = await ref
                        .read(recordingRepositoryProvider)
                        .downloadAudio(minutes.id);
                    final result = await OpenFilex.open(path);
                    if (result.type != ResultType.done && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('暂时无法播放：${result.message}')),
                      );
                    }
                  } on Object catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('没有可播放的原音：${apiErrorMessage(error)}'),
                        ),
                      );
                    }
                  }
                },
              ),
              ListTile(
                leading: LineIcon(AppIcons.refresh, color: c.ink),
                title: Text(
                  '重新用原文生成纪要',
                  style: AppText.bodyStrong.copyWith(color: c.ink),
                ),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  try {
                    await runWithAiConsentRetry<Minutes>(
                      context: context,
                      ref: ref,
                      recordingId: minutes.id,
                      action: () => ref
                          .read(recordingRepositoryProvider)
                          .generateMinute(minutes.id),
                    );
                    ref.invalidate(minutesDetailProvider(minutes.id));
                    ref.invalidate(minutesListProvider);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已按最新转写重新生成')),
                      );
                    }
                  } on ApiException catch (error) {
                    if (context.mounted) {
                      final pending = error.code == 'MINUTE_GENERATION_PENDING';
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            pending
                                ? '已提交重新生成，完成后请下拉刷新'
                                : '生成失败：${apiErrorMessage(error)}',
                          ),
                        ),
                      );
                    }
                  } on Object catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('生成失败：${apiErrorMessage(error)}'),
                        ),
                      );
                    }
                  }
                },
              ),
              ListTile(
                leading: LineIcon(AppIcons.trash, color: c.red),
                title: Text(
                  '删除这节课的录音与纪要',
                  style: AppText.bodyStrong.copyWith(color: c.red),
                ),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final confirmed = await _confirmDelete(context);
                  if (!confirmed || !context.mounted) return;
                  try {
                    await ref
                        .read(recordingRepositoryProvider)
                        .deleteRecording(minutes.id);
                    // 远端删除成功后，再清理此前下载/播放的本地临时原音。
                    await deleteRecordingTempAudio(minutes.id);
                    ref.invalidate(minutesListProvider);
                    if (!context.mounted) return;
                    context.pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('录音、转写和纪要已删除')),
                    );
                  } on Object catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('删除失败：${apiErrorMessage(error)}')),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 删除前明确告知级联范围，避免误触不可恢复的音频与转写。
  Future<bool> _confirmDelete(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除这段录音？'),
        content: const Text('音频、转写、课堂纪要和相关原文都会删除，且无法恢复。已写入的待办不会自动删除。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// 将结构化纪要整理为可粘贴到笔记应用的纯文本，保留重点与待办原文依据。
  String _minutesAsPlainText(Minutes minutes) {
    final buffer = StringBuffer()
      ..writeln(minutes.topic)
      ..writeln('关键词：${minutes.keywords.join('、')}')
      ..writeln('\n知识点');
    for (final point in minutes.keyPoints) {
      buffer.writeln('- $point');
    }
    if (minutes.emphasis.isNotEmpty) {
      buffer.writeln('\n重点');
      for (final point in minutes.emphasis) {
        buffer.writeln('- ${point.text}（原文：${point.quote}）');
      }
    }
    if (minutes.todos.isNotEmpty) {
      buffer.writeln('\n作业与待办');
      for (final todo in minutes.todos) {
        buffer.writeln(
          '- ${todo.text}${todo.quote.isEmpty ? '' : '（依据：${todo.quote}）'}',
        );
      }
    }
    if (minutes.transcript.isNotEmpty) {
      buffer.writeln('\n课堂原文');
      for (final segment in minutes.transcript) {
        buffer.writeln(segment.text);
      }
    }
    return buffer.toString();
  }
}

/// 关键词行
class _KeywordsRow extends StatelessWidget {
  const _KeywordsRow({required this.keywords});

  final List<String> keywords;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: Wrap(
        spacing: Gap.sm,
        runSpacing: Gap.sm,
        children: <Widget>[
          for (final kw in keywords)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.md,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: c.paperSunken,
                borderRadius: Radii.pillBr,
              ),
              child: Text(
                kw,
                style: AppText.caption.copyWith(
                  color: c.inkSoft,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 内容区块
class _Block extends StatelessWidget {
  const _Block({
    required this.title,
    required this.icon,
    required this.count,
    required this.children,
  });

  final String title;
  final IconData icon;
  final int count;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.md),
          child: Row(
            children: <Widget>[
              LineIcon(icon, size: IconSize.sm, color: c.blue),
              const SizedBox(width: Gap.sm),
              Text(title, style: AppText.bodyStrong.copyWith(color: c.ink)),
              const SizedBox(width: Gap.sm),
              Text('$count', style: AppText.mono.copyWith(color: c.pencil)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.page),
          child: Column(children: children),
        ),
      ],
    );
  }
}

/// 圆点列表行
class _BulletRow extends StatelessWidget {
  const _BulletRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(top: 8, right: Gap.md),
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.blue),
          ),
          Expanded(
            child: Text(
              text,
              style: AppText.body.copyWith(color: c.ink, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}

/// 重点卡：荧光笔 + 原文依据
class _EmphasisCard extends StatelessWidget {
  const _EmphasisCard({required this.point});

  final EmphasisPoint point;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return AppCard(
      padding: const EdgeInsets.all(Gap.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          HighlighterText(
            text: point.text,
            style: AppText.bodyStrong.copyWith(color: c.ink, height: 1.55),
          ),
          const SizedBox(height: Gap.md),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(Gap.md),
            decoration: BoxDecoration(
              color: c.paperSunken,
              borderRadius: Radii.controlBr,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                LineIcon(AppIcons.quote, size: 13, color: c.pencil),
                const SizedBox(width: Gap.sm),
                Expanded(
                  child: Text(
                    point.quote,
                    style: AppText.caption.copyWith(
                      color: c.pencil,
                      height: 1.55,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 纪要里的待办行
class _TodoRow extends ConsumerStatefulWidget {
  const _TodoRow({
    required this.minutesId,
    required this.todoIndex,
    required this.todo,
  });

  final String minutesId;
  final int todoIndex;
  final MinutesTodo todo;

  @override
  ConsumerState<_TodoRow> createState() => _TodoRowState();
}

class _TodoRowState extends ConsumerState<_TodoRow> {
  bool _submitting = false;

  /// 把这条纪要待办写入时间轴，并同步今日页和待办列表
  Future<void> _confirm() async {
    if (_submitting || widget.todo.confirmed) return;
    setState(() => _submitting = true);
    try {
      await ref
          .read(recordingRepositoryProvider)
          .confirmTodo(widget.minutesId, widget.todoIndex);
      ref
        ..invalidate(minutesDetailProvider(widget.minutesId))
        ..invalidate(minutesListProvider)
        ..invalidate(todayDdlsProvider)
        ..invalidate(ddlListProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已加入待办')));
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final todo = widget.todo;

    return AppCard(
      padding: const EdgeInsets.all(Gap.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              LineIcon(AppIcons.circleCheck, size: IconSize.md, color: c.green),
              const SizedBox(width: Gap.sm),
              Expanded(
                child: Text(
                  todo.text,
                  style: AppText.bodyStrong.copyWith(color: c.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 2,
                height: 16,
                margin: const EdgeInsets.only(top: 3, right: Gap.sm),
                color: c.amber,
              ),
              Expanded(
                child: Text(
                  todo.quote,
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.md),
          Row(
            children: <Widget>[
              if (todo.dueAt != null)
                Expanded(
                  child: AppTag(
                    '${todo.dueAt!.month} 月 ${todo.dueAt!.day} 日 '
                    '${todo.dueAt!.hour.toString().padLeft(2, '0')}:'
                    '${todo.dueAt!.minute.toString().padLeft(2, '0')} 截止',
                    tone: TagTone.blue,
                    icon: AppIcons.clock,
                  ),
                )
              else
                Expanded(
                  child: Text(
                    '未识别到截止时间',
                    style: AppText.caption.copyWith(color: c.pencilFaint),
                  ),
                ),
              // 没有截止时间时不编造日期，也不提供「写入」按钮。
              if (todo.dueAt != null) ...<Widget>[
                const SizedBox(width: Gap.sm),
                GhostButton(
                  label: todo.confirmed
                      ? '已加入待办'
                      : (_submitting ? '加入中…' : '加入待办'),
                  icon: todo.confirmed ? AppIcons.check : AppIcons.plus,
                  color: todo.confirmed ? c.green : c.blue,
                  onTap: todo.confirmed || _submitting ? null : _confirm,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 转写原文行
class _TranscriptRow extends StatelessWidget {
  const _TranscriptRow({required this.segment});

  final TranscriptSegment segment;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 46,
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              segment.timeLabel,
              style: AppText.mono.copyWith(color: c.pencilFaint),
            ),
          ),
        ),
        const SizedBox(width: Gap.sm),
        Expanded(
          child: _Emphasized(text: segment.text, emphasis: segment.emphasis),
        ),
      ],
    );
  }
}

/// 强调词高亮
class _Emphasized extends StatelessWidget {
  const _Emphasized({required this.text, required this.emphasis});

  final String text;
  final List<String> emphasis;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final base = AppText.bodySm.copyWith(color: c.inkSoft, height: 1.65);

    if (emphasis.isEmpty) return Text(text, style: base);

    final regex = RegExp(emphasis.map(RegExp.escape).join('|'));
    final spans = <TextSpan>[];
    var cursor = 0;

    for (final match in regex.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: TextStyle(
            backgroundColor: c.amber,
            color: c.ink,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return Text.rich(TextSpan(children: spans), style: base);
  }
}
