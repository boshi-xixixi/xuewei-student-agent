/// 学委 · 纪要列表
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/files/file_share.dart';
import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../domain/models.dart';
import '../../domain/repositories.dart';
import '../record/record_page.dart';
import '../record/recording_consent.dart';

/// 纪要列表
class MinutesListPage extends ConsumerStatefulWidget {
  const MinutesListPage({super.key});

  @override
  ConsumerState<MinutesListPage> createState() => _MinutesListPageState();
}

class _MinutesListPageState extends ConsumerState<MinutesListPage> {
  /// 课程筛选；null 表示全部
  String? _courseFilter;

  /// 轮询定时器只在存在处理中录音时运行，离开页面立即释放。
  Timer? _pollTimer;

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  /// 根据真实 ASR 状态启停轻量轮询；不模拟进度百分比。
  void _syncPolling(List<RecordingSummary> recordings) {
    final hasProcessing = recordings.any(
      (item) => item.asrStatus == 'queued' || item.asrStatus == 'transcribing',
    );
    if (hasProcessing) {
      _pollTimer ??= Timer.periodic(const Duration(seconds: 8), (_) {
        ref.invalidate(recordingsProvider);
        ref.invalidate(minutesListProvider);
      });
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final minutes = ref.watch(minutesListProvider);
    final recordings = ref.watch(recordingsProvider).value ?? const [];
    final courseMap = ref.watch(courseMapProvider).value ?? const {};
    _syncPolling(recordings);

    return DetailScaffold(
      title: '课堂纪要',
      subtitle: minutes.value == null
          ? '加载中…'
          : '一共 ${minutes.value!.length} 份',
      onRefresh: () async {
        ref.invalidate(minutesListProvider);
        ref.invalidate(recordingsProvider);
        await Future.wait([
          ref.read(minutesListProvider.future),
          ref.read(recordingsProvider.future),
        ]);
      },
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 课程筛选
          if (courseMap.isNotEmpty)
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Gap.page),
                children: <Widget>[
                  _FilterChip(
                    label: '全部',
                    selected: _courseFilter == null,
                    onTap: () => setState(() => _courseFilter = null),
                  ),
                  for (final course in courseMap.values)
                    Padding(
                      padding: const EdgeInsets.only(left: Gap.sm),
                      child: _FilterChip(
                        label: course.shortName,
                        selected: _courseFilter == course.id,
                        onTap: () => setState(() => _courseFilter = course.id),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: Gap.xl),
          AsyncView<List<Minutes>>(
            value: minutes,
            onRetry: () => ref.invalidate(minutesListProvider),
            loading: const Padding(
              padding: EdgeInsets.symmetric(horizontal: Gap.page),
              child: Skeleton(
                child: Column(
                  children: <Widget>[
                    SkeletonBox(height: 110, radius: Radii.cardBr),
                    SizedBox(height: Gap.md),
                    SkeletonBox(height: 110, radius: Radii.cardBr),
                  ],
                ),
              ),
            ),
            builder: (list) {
              final filtered = _courseFilter == null
                  ? list
                  : list.where((m) => m.courseId == _courseFilter).toList();
              final minuteRecordingIds = list.map((m) => m.id).toSet();
              final pending = recordings
                  .where((r) => !minuteRecordingIds.contains(r.id))
                  .where(
                    (r) => _courseFilter == null || r.courseId == _courseFilter,
                  )
                  .toList();

              if (filtered.isEmpty && pending.isEmpty) {
                return EmptyState(
                  icon: AppIcons.doc,
                  title: '暂无课堂纪要',
                  description: '录音后可转写文字并生成纪要。',
                  actionLabel: '去录音',
                  onAction: () => context.go('/record'),
                );
              }

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.page),
                child: Column(
                  children: <Widget>[
                    for (final recording in pending)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.md),
                        child: _PendingRecordingCard(recording: recording),
                      ),
                    for (var i = 0; i < filtered.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.md),
                        child: FadeUpIn(
                          index: i,
                          child: MinutesCard(minutes: filtered[i]),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
          SizedBox(
            height: Gap.lg,
            child: ColoredBox(color: c.paper),
          ),
        ],
      ),
    );
  }
}

/// 尚未生成纪要的录音：提供真实的转写/生成入口与状态。
class _PendingRecordingCard extends ConsumerStatefulWidget {
  const _PendingRecordingCard({required this.recording});

  final RecordingSummary recording;

  @override
  ConsumerState<_PendingRecordingCard> createState() =>
      _PendingRecordingCardState();
}

class _PendingRecordingCardState extends ConsumerState<_PendingRecordingCard> {
  bool _busy = false;
  String? _message;

  /// 下载并分享尚未生成纪要的录音原音。
  Future<void> _shareAudio() async {
    final confirmed = await confirmFileShare(
      context,
      title: '分享录音原音',
      fileName: '课堂录音-${widget.recording.id}.wav',
      containsRecording: true,
    );
    if (!confirmed || !mounted) return;
    try {
      final fileName = '课堂录音-${widget.recording.id}.wav';
      final path = await ref
          .read(recordingRepositoryProvider)
          .downloadAudioAs(widget.recording.id, fileName);
      if (!mounted) return;
      await shareLocalFile(
        context,
        path: path,
        fileName: fileName,
        mimeType: 'audio/wav',
        text: '课堂录音',
      );
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('录音准备失败：${apiErrorMessage(error)}')),
        );
      }
    }
  }

  /// 先转写再生成；异步队列只代表已受理，不提前展示纪要。
  Future<void> _process() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = '转写中，长录音可能需要几分钟…';
    });
    try {
      final repo = ref.read(recordingRepositoryProvider);
      var status = widget.recording.asrStatus;
      if (status != 'completed') {
        status = await runWithAiConsentRetry<String>(
          context: context,
          ref: ref,
          recordingId: widget.recording.id,
          action: () => repo.transcribe(widget.recording.id),
        );
      }
      if (!mounted) return;
      if (status != 'completed') {
        final message = switch (status) {
          'failed' => '转写没有开始或未能完成，请稍后重试。',
          'not_queued' => '后台转写队列暂不可用，尚未开始识别，请稍后重试。',
          'queued' => '转写任务已排队，完成后会自动刷新。',
          'transcribing' => '正在识别，完成后会自动刷新。',
          _ => '转写尚未完成，请稍后刷新查看。',
        };
        setState(() => _message = message);
        return;
      }
      setState(() => _message = '转写完成，正在生成纪要…');
      final minute = await runWithAiConsentRetry<Minutes>(
        context: context,
        ref: ref,
        recordingId: widget.recording.id,
        action: () => repo.generateMinute(widget.recording.id),
      );
      ref.invalidate(minutesListProvider);
      ref.invalidate(recordingsProvider);
      if (!mounted) return;
      context.push('/record/minutes/${minute.id}');
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == 'MINUTE_GENERATION_PENDING') {
        setState(() => _message = '纪要正在生成，完成后会自动出现在列表中。');
        ref.invalidate(recordingsProvider);
        ref.invalidate(minutesListProvider);
        _pollMinuteUntilReady();
      } else {
        setState(() => _message = apiErrorMessage(error));
      }
    } on Object catch (error) {
      if (mounted) setState(() => _message = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 纪要生成期间每 8 秒读取一次详情；最多等待约 5 分钟，超时保留手动刷新。
  Future<void> _pollMinuteUntilReady() async {
    final repository = ref.read(recordingRepositoryProvider);
    for (var attempt = 0; attempt < 38; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 8));
      if (!mounted) return;
      try {
        final minute = await repository.minutesById(widget.recording.id);
        if (!mounted) return;
        ref.invalidate(minutesListProvider);
        ref.invalidate(recordingsProvider);
        if (!mounted) return;
        context.push('/record/minutes/${minute.id}');
        return;
      } on ApiException catch (error) {
        if (error.code != 'MINUTE_NOT_READY') {
          if (mounted) setState(() => _message = apiErrorMessage(error));
          return;
        }
      } on Object {
        // 单次网络失败不终止轮询，下一轮继续；不向用户展示伪造进度。
      }
    }
    if (mounted) {
      setState(() => _message = '还在生成，可以稍后下拉刷新；完成后也会收到通知。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final r = widget.recording;
    final isProcessing =
        r.asrStatus == 'queued' || r.asrStatus == 'transcribing';
    final canProcess = r.hasAudio && !_busy && !isProcessing;
    final statusText = !r.hasAudio
        ? '没有可转写的音频'
        : switch (r.asrStatus) {
            'completed' => '转写完成，可生成纪要',
            'queued' => '已排队，开始转写后会自动更新',
            'transcribing' => '正在转写，完成后会自动更新',
            'failed' => r.failureReason ?? '转写失败，请重试',
            _ => '等待转写',
          };
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              LineIcon(AppIcons.waveform, color: c.blue),
              const SizedBox(width: Gap.sm),
              Expanded(
                child: Text(
                  '课堂录音 · ${r.durationSec ~/ 60} 分 ${r.durationSec % 60} 秒',
                  style: AppText.cardTitle.copyWith(color: c.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          Text(
            _message ?? statusText,
            style: AppText.caption.copyWith(color: c.pencil),
          ),
          const SizedBox(height: Gap.md),
          Row(
            children: <Widget>[
              Expanded(
                child: PrimaryButton(
                  label: _busy
                      ? '处理中…'
                      : isProcessing
                      ? '正在转写…'
                      : (r.asrStatus == 'completed' ? '生成课堂纪要' : '转写并生成纪要'),
                  icon: AppIcons.sparkle,
                  loading: _busy,
                  onTap: canProcess ? _process : null,
                ),
              ),
              const SizedBox(width: Gap.sm),
              CircleIconButton(
                icon: AppIcons.share,
                semanticLabel: '分享录音原音',
                onTap: _shareAudio,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 筛选胶囊
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.blue : c.paperElevated,
          borderRadius: Radii.pillBr,
          border: Border.all(color: selected ? c.blue : c.hairlineStrong),
        ),
        child: Text(
          label,
          style: AppTextLabel.style(selected ? c.onBlue : c.inkSoft),
        ),
      ),
    );
  }
}

/// 筛选胶囊文字样式
abstract final class AppTextLabel {
  static TextStyle style(Color color) =>
      TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: color);
}
