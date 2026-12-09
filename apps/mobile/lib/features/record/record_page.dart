/// 学委 · 录音
///
/// 核心链路：手动确认开录 → 实时字幕 → 纪要。
/// 录音默认每次手动确认，确认后记住该课偏好，不自动开录。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/config.dart';
import '../../core/icons.dart';
import '../../core/pcm_volume.dart';
import '../../core/providers.dart';
import '../../core/recording_temp_files.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/wav_file_writer.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../data/remote/realtime_asr_client.dart';
import '../../domain/legal.dart';
import '../../domain/models.dart';
import 'recording_consent.dart';

/// 录音状态
enum RecordState { idle, recording, paused }

/// 录音屏
class RecordPage extends ConsumerStatefulWidget {
  const RecordPage({super.key});

  @override
  ConsumerState<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends ConsumerState<RecordPage> {
  RecordState _state = RecordState.idle;
  int _elapsedSec = 0;
  Timer? _timer;
  final List<TranscriptSegment> _segments = <TranscriptSegment>[];

  /// 模拟字幕流的定时器
  Timer? _captionTimer;
  int _captionCursor = 0;

  /// 页面滚动控制：新字幕出现时自动跟随到底部
  final ScrollController _scrollController = ScrollController();

  /// 初始不自动滚动，避免把计时和停止按钮顶出屏幕；
  /// 用户主动翻到字幕底部后，才跟随最新一句。
  bool _followCaptions = false;

  /// 后端录音 id
  String? _recordingId;
  bool _creatingSession = false;

  /// 真实麦克风与实时 ASR
  final AudioRecorder _audioRecorder = AudioRecorder();
  RealtimeAsrClient? _asr;
  StreamSubscription<List<int>>? _pcmSub;
  StreamSubscription<AsrTranscript>? _asrTextSub;
  StreamSubscription<String>? _asrErrorSub;

  /// 最近 28 个采样窗口的音量（0..1），驱动真实声波。
  final ValueNotifier<List<double>> _levels = ValueNotifier<List<double>>(
    List<double>.filled(28, 0),
  );
  DateTime? _lastLevelAt;
  bool _micActive = false;
  bool _pauseBusy = false;
  bool _stopping = false;

  /// 本次录音的本地 WAV 文件；实时识别失败也能课后补传。
  WavFileWriter? _wavWriter;
  String? _wavPath;
  Future<void> _wavWrites = Future<void>.value();
  bool _captureFailed = false;

  /// 仅 Mock 或显式保存演示转写时展示预置字幕；
  /// 默认真实模式没有 ASR，不能把示例文本伪装成课堂转写。
  bool get _demoCaptions =>
      AppConfig.useMockData || AppConfig.saveDemoTranscript;

  @override
  void dispose() {
    _timer?.cancel();
    _captionTimer?.cancel();
    _pcmSub?.cancel();
    _asrTextSub?.cancel();
    _asrErrorSub?.cancel();
    _wavWriter?.discard();
    _audioRecorder.dispose();
    _asr?.close();
    // 不等待清理结果，也不删除可能尚未上传成功的新录音。
    unawaited(cleanupExpiredRecordingTempFiles());
    _scrollController.dispose();
    _levels.dispose();
    super.dispose();
  }

  /// 用户向上翻看旧字幕时暂停自动跟随；重新滚到底部后恢复
  bool _onScrollUpdate(ScrollUpdateNotification notification) {
    final delta = notification.scrollDelta ?? 0;
    if (delta < -12) {
      _followCaptions = false;
    } else if (_scrollController.hasClients) {
      final position = _scrollController.position;
      if (position.pixels >= position.maxScrollExtent - 160) {
        _followCaptions = true;
      }
    }
    return false;
  }

  /// 等新字幕完成布局后，平滑滚动到最新一句
  void _scrollToLatestCaption() {
    if (!_followCaptions) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      _scrollController.animateTo(
        position.maxScrollExtent,
        duration: Motion.base,
        curve: Curves2.out,
      );
    });
  }

  Future<void> _start() async {
    if (_creatingSession || _stopping || _state != RecordState.idle) return;

    // 未完成必要授权前不创建会话，也不请求麦克风或开始采集。
    final consent = await showRecordingConsentDialog(
      context,
      voiceQuestion: false,
    );
    if (consent == null || !mounted) return;

    _creatingSession = true;
    setState(() {});
    final session = ref.read(recordSessionProvider).value;
    final clientId =
        '${DateTime.now().microsecondsSinceEpoch}_${session?.id ?? 'free'}';
    final useRealtimeAsr = !_demoCaptions && consent.aiProcessingConfirmed;
    try {
      // 先在后端创建录音会话；失败时不假装正在录音。
      final id = await ref
          .read(recordingRepositoryProvider)
          .startRecording(
            clientRecordingId: clientId,
            courseId: session?.courseId,
            sessionId: session?.id,
            startedAt: DateTime.now(),
            asrMode: useRealtimeAsr ? 'realtime' : 'audio_only',
            participantsConfirmed: true,
            uploadConfirmed: true,
            aiProcessingConfirmed: consent.aiProcessingConfirmed,
            privacyVersion: kCurrentPrivacyVersion,
            consentScopeVersion: kRecordingConsentScopeVersion,
          );
      if (!mounted) return;
      _recordingId = id;
      await _startCapture(recordingId: id, sendToAsr: useRealtimeAsr);
      if (!mounted) return;
      setState(() {
        _state = RecordState.recording;
        _elapsedSec = 0;
        _segments.clear();
        _captionCursor = 0;
        _lastLevelAt = null;
        _captureFailed = false;
        _levels.value = List<double>.filled(28, 0);
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _state == RecordState.recording) {
          setState(() => _elapsedSec++);
        }
      });
      if (_demoCaptions) {
        _startCaptionStream();
      }
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(apiErrorMessage(error))));
    } finally {
      _creatingSession = false;
      if (mounted) setState(() {});
    }
  }

  /// 请求麦克风并开始采集。
  ///
  /// 每一帧都先计算真实音量；仅在已连接 ASR 时同时上行 PCM。
  /// 即使后端没有配置语音识别，波形仍会跟随麦克风变化。
  Future<void> _startCapture({
    required String recordingId,
    required bool sendToAsr,
  }) async {
    if (!await _audioRecorder.hasPermission()) {
      throw const ApiException(
        code: 'MIC_DENIED',
        message: '没有麦克风权限，请在系统设置中允许录音',
      );
    }

    // 先建立本地文件，再连接 ASR；识别服务不可用不应阻止录音和留存。
    if (!AppConfig.useMockData) {
      final tempDir = await getTemporaryDirectory();
      final path = '${tempDir.path}/xuewei-$recordingId-recording.wav';
      final writer = WavFileWriter(path);
      await writer.open();
      _wavWriter = writer;
      _wavPath = path;
    }

    if (sendToAsr) {
      try {
        final token = await ref.read(tokenStoreProvider).readAccess();
        if (token == null) {
          throw const ApiException(code: 'NO_SESSION', message: '登录已失效，请重新登录');
        }
        final asr = RealtimeAsrClient();
        _asr = asr;
        await asr.connect(recordingId: recordingId, accessToken: token);
        if (!mounted) return;
        _asrTextSub = asr.transcripts.listen((item) {
          if (!mounted || !item.text.trim().isNotEmpty) return;
          setState(() {
            final next = TranscriptSegment(
              startMs: _elapsedSec * 1000,
              endMs: (_elapsedSec + 2) * 1000,
              text: item.text.trim(),
            );
            // 上游会反复返回当前整句；按 startMs 替换最后一句，避免字幕重复堆叠。
            if (_segments.isNotEmpty && _segments.last.text == next.text) {
              return;
            }
            if (!item.definite && _segments.isNotEmpty) {
              _segments.last = next;
            } else {
              _segments.add(next);
            }
          });
          _scrollToLatestCaption();
        });
        _asrErrorSub = asr.errors.listen((message) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(message)));
          }
        });
      } on Object catch (error) {
        // 实时转写失败时降级为纯录音；停止后可上传音频做课后转写。
        await _asrTextSub?.cancel();
        await _asrErrorSub?.cancel();
        await _asr?.close();
        _asr = null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('实时字幕暂不可用，仍会保存录音：${apiErrorMessage(error)}'),
            ),
          );
        }
      }
    }

    final stream = await _audioRecorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
      ),
    );
    _micActive = true;
    _pcmSub = stream.listen(
      (bytes) {
        _appendVolume(bytes);
        final writer = _wavWriter;
        if (writer != null) {
          // 文件写入必须按音频帧顺序执行，避免异步落盘造成杂音或长度错误。
          _wavWrites = _wavWrites
              .then((_) => writer.writeBytes(bytes))
              .catchError((Object error) {
                _captureFailed = true;
              });
        }
        if (_state == RecordState.recording) _asr?.sendPcm(bytes);
      },
      onError: (Object error) {
        _captureFailed = true;
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('麦克风采集中断，请停止后重新开始')));
        }
      },
    );
  }

  /// 每约 90ms 采样一次音量，左移历史窗口形成滚动的声波。
  void _appendVolume(List<int> bytes) {
    if (!_micActive || _state != RecordState.recording) return;
    final now = DateTime.now();
    final last = _lastLevelAt;
    if (last != null && now.difference(last).inMilliseconds < 90) return;
    _lastLevelAt = now;

    final next = List<double>.of(_levels.value)..removeAt(0);
    next.add(pcm16Volume(bytes));
    _levels.value = next;
  }

  /// 模拟实时字幕：每隔 2.4 秒推入一句
  void _startCaptionStream() {
    const samples = <TranscriptSegment>[
      TranscriptSegment(
        startMs: 623000,
        endMs: 648000,
        text: '今天我们来讲第八章的内容，这个要考，大家注意听。',
        emphasis: <String>['这个要考'],
      ),
      TranscriptSegment(
        startMs: 705000,
        endMs: 728000,
        text: '这个公式很重要，期末考试会用到。',
        emphasis: <String>['这个公式很重要'],
      ),
      TranscriptSegment(
        startMs: 738000,
        endMs: 762000,
        text: '偏导数存在推不出全微分存在，偏导数必须连续。',
      ),
      TranscriptSegment(
        startMs: 812000,
        endMs: 836000,
        text: '作业下周三之前交，不要迟交。',
        emphasis: <String>['下周三之前交'],
      ),
      TranscriptSegment(
        startMs: 920000,
        endMs: 946000,
        text: '习题一到十题，今天晚上之前交到学习通。',
      ),
    ];

    _captionTimer?.cancel();
    _captionTimer = Timer.periodic(const Duration(milliseconds: 2400), (_) {
      if (!mounted || _state != RecordState.recording) return;
      if (_captionCursor >= samples.length) return;
      final sample = samples[_captionCursor++];
      setState(() {
        // 时间戳跟随本次录音的真实进度，而不是写死的 10:23。
        _segments.add(
          TranscriptSegment(
            startMs: _elapsedSec * 1000,
            endMs: (_elapsedSec + 2) * 1000,
            text: sample.text,
            emphasis: sample.emphasis,
          ),
        );
      });
      _scrollToLatestCaption();
    });
  }

  /// 暂停/继续麦克风采集与计时；操作失败时回滚到原状态。
  Future<void> _togglePause() async {
    if (_pauseBusy) return;
    _pauseBusy = true;
    final wasRecording = _state == RecordState.recording;
    final nextState = wasRecording ? RecordState.paused : RecordState.recording;
    try {
      if (wasRecording) {
        await _audioRecorder.pause();
      } else {
        await _audioRecorder.resume();
      }
      if (!mounted) return;
      setState(() => _state = nextState);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('切换录音状态失败：${apiErrorMessage(error)}')),
        );
      }
    } finally {
      _pauseBusy = false;
    }
  }

  Future<void> _stop() async {
    if (_stopping) return;
    _stopping = true;
    setState(() {});
    _timer?.cancel();
    _captionTimer?.cancel();
    _micActive = false;
    final id = _recordingId;
    final seconds = _elapsedSec;
    final wasPaused = _state == RecordState.paused;
    var uploadSucceeded = false;
    setState(() => _state = RecordState.idle);

    try {
      await _pcmSub?.cancel();
      if (wasPaused) {
        // 暂停态下部分平台的 stop 不会再恢复采集，先 resume 再释放。
        await _audioRecorder.resume();
      }
      await _audioRecorder.stop();
      await _wavWrites;
      final pcmBytes = await _wavWriter?.close();
      _wavWriter = null;
      final audioPath = _wavPath;
      _wavPath = null;
      await _asr?.stop();
      await _asr?.close();
      _asr = null;
      if (id != null) {
        final repo = ref.read(recordingRepositoryProvider);
        await repo.stopRecording(id, seconds);
        if (!AppConfig.useMockData &&
            audioPath != null &&
            (pcmBytes ?? 0) > 3200 &&
            !_captureFailed) {
          await repo.uploadAudio(id, audioPath);
          uploadSucceeded = true;
        }
        if (uploadSucceeded && audioPath != null) {
          // 只有原音确实上传成功才删除本地临时 WAV；失败时保留供重试。
          await deleteLocalRecordingTempFile(audioPath);
        }
        if (_demoCaptions && AppConfig.saveDemoTranscript) {
          await repo.saveTranscript(id, _segments);
        }
        ref.invalidate(usageProvider);
        ref.invalidate(minutesListProvider);
      }
      if (!mounted) return;
      _showSavedSheet(seconds, recordingId: id, audioUploaded: uploadSucceeded);
    } on Object catch (error) {
      if (!mounted) return;
      _showSavedSheet(
        seconds,
        recordingId: id,
        audioUploaded: uploadSucceeded,
        syncError: apiErrorMessage(error),
      );
    } finally {
      _recordingId = null;
      _stopping = false;
      if (mounted) setState(() {});
    }
  }

  /// 停止后的真实状态：录音已结束，可继续课后转写，不冒充 AI 纪要已生成
  void _showSavedSheet(
    int seconds, {
    String? recordingId,
    bool audioUploaded = false,
    String? syncError,
  }) {
    final c = XueweiColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.paperElevated,
      builder: (ctx) => _RecordingSavedSheet(
        elapsedSec: seconds,
        segmentCount: _segments.length,
        recordingId: recordingId,
        audioUploaded: audioUploaded,
        syncError: syncError,
        onOpenMinutes: () => context.push('/record/minutes'),
      ),
    );
  }

  /// 切换前确认：录音中不允许直接换课，避免字幕混在一起
  Future<void> _pickSession() async {
    if (_state != RecordState.idle) return;
    final sessions =
        ref.read(todaySessionsProvider).value ?? const <CourseSession>[];
    final courseMap = ref.read(courseMapProvider).value ?? const {};
    final selectedId = ref.read(selectedRecordSessionProvider)?.id;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: XueweiColors.of(context).paperElevated,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '选择本次录音的课程',
                  style: AppText.headline.copyWith(
                    color: XueweiColors.of(context).ink,
                  ),
                ),
                const SizedBox(height: Gap.md),
                if (sessions.isEmpty)
                  Text(
                    '今天没有课次，可直接开始临时录音。',
                    style: AppText.bodySm.copyWith(
                      color: XueweiColors.of(context).pencil,
                    ),
                  ),
                for (final s in sessions)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: LineIcon(
                      AppIcons.book,
                      color: XueweiColors.of(context).blue,
                    ),
                    title: Text(courseMap[s.courseId]?.name ?? '未知课程'),
                    subtitle: Text(
                      '${s.startTime}-${s.endTime} · '
                      '${courseMap[s.courseId]?.room ?? '待定'}',
                    ),
                    trailing: s.id == selectedId
                        ? LineIcon(
                            AppIcons.check,
                            color: XueweiColors.of(context).blue,
                          )
                        : null,
                    onTap: () {
                      ref
                          .read(selectedRecordSessionProvider.notifier)
                          .select(s);
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final usage = ref.watch(usageProvider).value;
    final session = ref.watch(recordSessionProvider).value;
    final course = ref.watch(courseMapProvider).value?[session?.courseId];

    return NotificationListener<ScrollUpdateNotification>(
      onNotification: _onScrollUpdate,
      child: PageScaffold(
        controller: _scrollController,
        title: '录音',
        kicker: _state == RecordState.idle
            ? '手动开始，随时暂停'
            : (_demoCaptions ? '转写中' : '录音中'),
        trailing: usage == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '今日剩余 ${usage.remainingMin} 分钟',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ),
        body: Column(
          children: <Widget>[
            ValueListenableBuilder<List<double>>(
              valueListenable: _levels,
              builder: (context, levels, _) {
                return _RecordHero(
                  state: _state,
                  elapsedSec: _elapsedSec,
                  levels: levels,
                  courseName: course?.name,
                  room: course?.room,
                  onStart: _creatingSession || _stopping ? null : _start,
                  startLabel: _stopping
                      ? '正在保存录音…'
                      : _creatingSession
                      ? '正在准备…'
                      : '开始录音',
                  onPickCourse: _pickSession,
                );
              },
            ),
            const SizedBox(height: Gap.xl),
            if (_state != RecordState.idle) ...<Widget>[
              _Controls(
                state: _state,
                stopping: _stopping,
                onPause: _togglePause,
                onStop: _stop,
              ),
              const SizedBox(height: Gap.xxl),
              _CaptionStream(segments: _segments, demoMode: _demoCaptions),
            ] else
              const _IdleHint(),
            const SizedBox(height: Gap.xxl),
            const _MinutesEntry(),
          ],
        ),
      ),
    );
  }
}

/// 录音主视觉：状态 + 计时器 + 波形
class _RecordHero extends StatelessWidget {
  const _RecordHero({
    required this.state,
    required this.elapsedSec,
    required this.levels,
    required this.courseName,
    required this.room,
    required this.onStart,
    required this.startLabel,
    required this.onPickCourse,
  });

  final RecordState state;
  final int elapsedSec;
  final List<double> levels;
  final String? courseName;
  final String? room;
  final VoidCallback? onStart;
  final String startLabel;
  final VoidCallback onPickCourse;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final recording = state == RecordState.recording;
    final paused = state == RecordState.paused;

    final h = elapsedSec ~/ 3600;
    final m = (elapsedSec % 3600) ~/ 60;
    final s = elapsedSec % 60;
    final label = h > 0
        ? '${_two(h)}:${_two(m)}:${_two(s)}'
        : '${_two(m)}:${_two(s)}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(Gap.xl, Gap.lg, Gap.xl, Gap.lg),
        child: Column(
          children: <Widget>[
            // 状态胶囊
            AnimatedContainer(
              duration: Motion.base,
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.md,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: recording ? c.redWash : c.paperSunken,
                borderRadius: Radii.pillBr,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (recording)
                    BreatheDot(color: c.red, size: 7, halo: false)
                  else
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: paused ? c.amberDeep : c.pencilFaint,
                      ),
                    ),
                  const SizedBox(width: Gap.sm),
                  Text(
                    recording ? '录音中' : (paused ? '已暂停' : '待开始'),
                    style: AppText.label.copyWith(
                      color: recording ? c.red : c.pencil,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gap.md),
            Text(label, style: AppText.timer.copyWith(color: c.ink)),
            const SizedBox(height: Gap.xs),
            Pressable(
              onTap: state == RecordState.idle ? onPickCourse : null,
              borderRadius: Radii.pillBr,
              pressedScale: 0.97,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.sm,
                  vertical: Gap.xs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        courseName == null
                            ? '临时录音'
                            : '$courseName · ${room ?? '教室待定'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(color: c.pencil),
                      ),
                    ),
                    if (state == RecordState.idle) ...<Widget>[
                      const SizedBox(width: 4),
                      LineIcon(AppIcons.chevronDown, size: 14, color: c.pencil),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: Gap.lg),
            if (state != RecordState.idle)
              Waveform(color: c.blue, levels: levels)
            else
              SizedBox(
                height: 40,
                child: Center(
                  child: Text(
                    '点击开始录音',
                    style: AppText.caption.copyWith(color: c.pencilFaint),
                  ),
                ),
              ),
            if (state == RecordState.idle) ...<Widget>[
              const SizedBox(height: Gap.lg),
              PrimaryButton(
                label: startLabel,
                icon: AppIcons.record,
                loading: onStart == null,
                onTap: onStart,
              ),
              const SizedBox(height: Gap.md),
              Text(
                AppConfig.useMockData || AppConfig.saveDemoTranscript
                    ? '录音只给你自己看，上传后会加密保存，90 天后自动清理。'
                    : '录音仅自己可见，开始前请确认已获得录制许可。',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: c.pencil),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _two(int v) => v.toString().padLeft(2, '0');
}

/// 录音控制按钮
class _Controls extends StatelessWidget {
  const _Controls({
    required this.state,
    required this.stopping,
    required this.onPause,
    required this.onStop,
  });

  final RecordState state;
  final bool stopping;
  final VoidCallback onPause;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final paused = state == RecordState.paused;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        CircleIconButton(
          icon: paused ? AppIcons.play : AppIcons.pause,
          size: 60,
          iconSize: IconSize.lg,
          border: c.hairlineStrong,
          semanticLabel: paused ? '继续' : '暂停',
          onTap: stopping ? null : onPause,
        ),
        const SizedBox(width: Gap.xxxl),
        Pressable(
          onTap: stopping ? null : onStop,
          borderRadius: BorderRadius.circular(72),
          pressedScale: 0.92,
          rippleColor: Colors.white,
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.red),
            child: Center(
              child: stopping
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : LineIcon(
                      AppIcons.stop,
                      size: IconSize.xl,
                      color: Colors.white,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 实时字幕流；未接入 ASR 时展示如实的能力状态说明
class _CaptionStream extends StatelessWidget {
  const _CaptionStream({required this.segments, required this.demoMode});

  final List<TranscriptSegment> segments;
  final bool demoMode;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          title: demoMode ? '字幕' : '听到的内容',
          count: demoMode ? segments.length : null,
          padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.md),
        ),
        if (!demoMode && segments.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: AppCard(
              elevated: false,
              color: c.paperSunken,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  LineIcon(AppIcons.record, size: IconSize.md, color: c.pencil),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: Text(
                      '正在录音。识别到的文字会显示在这里。',
                      style: AppText.bodySm.copyWith(color: c.pencil),
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (segments.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: AppCard(
              elevated: false,
              color: c.paperSunken,
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(c.blue),
                    ),
                  ),
                  const SizedBox(width: Gap.md),
                  Text(
                    '正在识别…',
                    style: AppText.bodySm.copyWith(color: c.pencil),
                  ),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < segments.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gap.md),
                    child: _CaptionLine(
                      segment: segments[i],
                      isLatest: i == segments.length - 1,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 单句字幕
class _CaptionLine extends StatelessWidget {
  const _CaptionLine({required this.segment, required this.isLatest});

  final TranscriptSegment segment;
  final bool isLatest;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Animate(
      key: ValueKey<String>('${segment.startMs}'),
      effects: <Effect>[
        FadeEffect(duration: Motion.base, curve: Curves2.out),
        SlideEffect(
          begin: const Offset(0, 0.14),
          end: Offset.zero,
          duration: Motion.base,
          curve: Curves2.out,
        ),
        ScaleEffect(
          begin: const Offset(0.98, 0.98),
          end: const Offset(1, 1),
          duration: Motion.base,
          curve: Curves2.out,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            segment.timeLabel,
            style: AppText.mono.copyWith(color: c.pencilFaint),
          ),
          const SizedBox(height: Gap.xs),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(Gap.md),
            decoration: BoxDecoration(
              color: c.paperElevated,
              borderRadius: Radii.cardBr,
              border: Border.all(
                color: isLatest ? c.blue.withValues(alpha: 0.4) : c.hairline,
              ),
              boxShadow: Shadows.cardFor(Theme.of(context).brightness, c.ink),
            ),
            child: _EmphasizedText(
              text: segment.text,
              emphasis: segment.emphasis,
            ),
          ),
        ],
      ),
    );
  }
}

/// 把老师强调的词用荧光笔标出
class _EmphasizedText extends StatelessWidget {
  const _EmphasizedText({required this.text, required this.emphasis});

  final String text;
  final List<String> emphasis;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final base = AppText.body.copyWith(color: c.ink, height: 1.6);

    if (emphasis.isEmpty) return Text(text, style: base);

    final pattern = emphasis.map(RegExp.escape).join('|');
    final regex = RegExp(pattern);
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

/// 空闲态提示
class _IdleHint extends StatelessWidget {
  const _IdleHint();

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: AppCard(
        elevated: false,
        color: c.paperSunken,
        padding: const EdgeInsets.all(Gap.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                LineIcon(AppIcons.shield, size: IconSize.md, color: c.blue),
                const SizedBox(width: Gap.sm),
                Text(
                  '录音前请注意',
                  style: AppText.bodyStrong.copyWith(color: c.ink),
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            ...<String>['每次需手动开始。', '请确认已获得课堂录制许可。', '录音仅自己可见，可随时删除。'].map(
              (line) => Padding(
                padding: const EdgeInsets.only(bottom: Gap.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 4,
                      height: 4,
                      margin: const EdgeInsets.only(top: 8, right: Gap.sm),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.pencil,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        line,
                        style: AppText.caption.copyWith(color: c.pencil),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 纪要入口
class _MinutesEntry extends ConsumerWidget {
  const _MinutesEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final minutes = ref.watch(minutesListProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(
          title: '课堂纪要',
          count: minutes.value?.length,
          actionLabel: '全部',
          onAction: () => context.push('/record/minutes'),
        ),
        AsyncView<List<Minutes>>(
          value: minutes,
          onRetry: () => ref.invalidate(minutesListProvider),
          loading: const Padding(
            padding: EdgeInsets.symmetric(horizontal: Gap.page),
            child: Skeleton(
              child: SkeletonBox(height: 96, radius: Radii.cardBr),
            ),
          ),
          builder: (list) {
            if (list.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(horizontal: Gap.page),
                child: EmptyState(
                  icon: AppIcons.doc,
                  title: '暂无课堂纪要',
                  description: '录音转写后，重点和作业会整理到这里。',
                ),
              );
            }

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < list.take(2).length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gap.md),
                      child: FadeUpIn(
                        index: i,
                        child: MinutesCard(minutes: list[i]),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// 纪要卡
class MinutesCard extends ConsumerWidget {
  const MinutesCard({super.key, required this.minutes});

  final Minutes minutes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final course = ref.watch(courseMapProvider).value?[minutes.courseId];
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AppCard(
      padding: const EdgeInsets.all(Gap.lg),
      onTap: () => context.push('/record/minutes/${minutes.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 4,
                height: 16,
                decoration: BoxDecoration(
                  color: course?.color(isDark: isDark) ?? c.blue,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: Gap.sm),
              Text(
                course?.name ?? '课程',
                style: AppText.caption.copyWith(color: c.pencil),
              ),
              const Spacer(),
              LineIcon(AppIcons.clock, size: 13, color: c.pencilFaint),
              const SizedBox(width: 3),
              Text(
                minutes.durationLabel,
                style: AppText.mono.copyWith(color: c.pencil),
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          Text(minutes.topic, style: AppText.cardTitle.copyWith(color: c.ink)),
          const SizedBox(height: Gap.md),
          Wrap(
            spacing: Gap.sm,
            runSpacing: Gap.sm,
            children: <Widget>[
              AppTag(
                '${minutes.keyPoints.length} 个知识点',
                tone: TagTone.blue,
                icon: AppIcons.layers,
              ),
              AppTag(
                '${minutes.emphasis.length} 处重点',
                tone: TagTone.amber,
                icon: AppIcons.sparkle,
              ),
              if (minutes.todos.isNotEmpty)
                AppTag(
                  '${minutes.todos.length} 项待办',
                  tone: TagTone.green,
                  icon: AppIcons.circleCheck,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 录音结束弹层：可直接触发课后转写，不把任务受理说成纪要完成。
class _RecordingSavedSheet extends ConsumerStatefulWidget {
  const _RecordingSavedSheet({
    required this.elapsedSec,
    required this.segmentCount,
    this.recordingId,
    this.audioUploaded = false,
    this.syncError,
    this.onOpenMinutes,
  });

  final int elapsedSec;
  final int segmentCount;
  final String? recordingId;
  final bool audioUploaded;
  final String? syncError;
  final VoidCallback? onOpenMinutes;

  @override
  ConsumerState<_RecordingSavedSheet> createState() =>
      _RecordingSavedSheetState();
}

class _RecordingSavedSheetState extends ConsumerState<_RecordingSavedSheet> {
  bool _processing = false;
  String? _status;
  String? _error;

  /// 上传成功后提交课后转写；同步接口返回 completed 时再生成纪要。
  Future<void> _transcribeAndSummarize() async {
    final id = widget.recordingId;
    if (id == null || _processing) return;
    setState(() {
      _processing = true;
      _status = '正在提交转写，长录音可能需要几分钟…';
      _error = null;
    });
    try {
      final repo = ref.read(recordingRepositoryProvider);
      final status = await runWithAiConsentRetry<String>(
        context: context,
        ref: ref,
        recordingId: id,
        action: () => repo.transcribe(id),
      );
      if (!mounted) return;
      if (status != 'completed') {
        if (status == 'failed' || status == 'not_queued') {
          setState(
            () => _status = status == 'not_queued'
                ? '后台转写队列暂不可用，尚未开始识别，请稍后重试。'
                : '转写失败，可稍后在纪要页重试。',
          );
          ref.invalidate(recordingsProvider);
          return;
        }
        final label = switch (status) {
          'queued' => '已排队',
          'transcribing' => '正在识别',
          _ => '尚未完成',
        };
        setState(() => _status = '$label，可离开此页，完成后在纪要页查看。');
        ref.invalidate(recordingsProvider);
        return;
      }
      setState(() => _status = '转写完成，正在生成纪要…');
      final minute = await runWithAiConsentRetry<Minutes>(
        context: context,
        ref: ref,
        recordingId: id,
        action: () => repo.generateMinute(id),
      );
      ref.invalidate(minutesListProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      context.push('/record/minutes/${minute.id}');
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code == 'MINUTE_GENERATION_PENDING') {
        setState(() => _status = '纪要正在后台生成，完成后会出现在课堂纪要列表。');
        ref.invalidate(recordingsProvider);
        return;
      }
      setState(() => _error = apiErrorMessage(error));
    } on Object catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final m = widget.elapsedSec ~/ 60;
    final s = widget.elapsedSec % 60;
    final canTranscribe = widget.audioUploaded && widget.recordingId != null;
    final message = widget.syncError ?? _error ?? _status;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.xl, Gap.md, Gap.xl, Gap.xl),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  XueweiAvatar(size: 40, label: '学'),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.audioUploaded ? '录音已保存' : '录音已结束',
                          style: AppText.headline.copyWith(color: c.ink),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '录了 $m 分 $s 秒',
                          style: AppText.caption.copyWith(color: c.pencil),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.xl),
              Container(
                padding: const EdgeInsets.all(Gap.lg),
                decoration: BoxDecoration(
                  color: message == null ? c.amberWash : c.paperSunken,
                  borderRadius: Radii.cardBr,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    LineIcon(
                      message == null ? AppIcons.sparkle : AppIcons.alert,
                      color: c.ink,
                      size: IconSize.md,
                    ),
                    const SizedBox(width: Gap.md),
                    Expanded(
                      child: Text(
                        message ??
                            (AppConfig.saveDemoTranscript
                                ? '已保存 ${widget.segmentCount} 段演示转写。'
                                : canTranscribe
                                ? '录音已保存，可立即转写并生成纪要，也可稍后处理。'
                                : '音频未完整上传，请检查麦克风权限和网络后重新录音。'),
                        style: AppText.bodySm.copyWith(color: c.ink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.xl),
              if (canTranscribe && !AppConfig.saveDemoTranscript) ...<Widget>[
                PrimaryButton(
                  label: _processing ? '处理中…' : '转写并生成纪要',
                  icon: AppIcons.sparkle,
                  loading: _processing,
                  onTap: _processing ? null : _transcribeAndSummarize,
                ),
                const SizedBox(height: Gap.sm),
              ],
              SecondaryButton(
                label: '看看课堂纪要',
                icon: AppIcons.arrowRight,
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onOpenMinutes?.call();
                },
              ),
              const SizedBox(height: Gap.sm),
              TextButton(
                onPressed: _processing
                    ? null
                    : () => Navigator.of(context).pop(),
                child: const Center(child: Text('先这样')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
