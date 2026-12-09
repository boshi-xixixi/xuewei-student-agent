/// 学委语音提问：按住说话，松开结束，识别文字确认后发送。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../data/remote/api_client.dart';
import '../../data/remote/realtime_asr_client.dart';
import '../../domain/legal.dart';
import '../record/recording_consent.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 显示语音输入弹层；识别完成后通过 [onQuestion] 回填问题。
class VoiceQuestionSheet extends ConsumerStatefulWidget {
  const VoiceQuestionSheet({super.key, required this.onQuestion});

  final ValueChanged<String> onQuestion;

  @override
  ConsumerState<VoiceQuestionSheet> createState() => _VoiceQuestionSheetState();
}

class _VoiceQuestionSheetState extends ConsumerState<VoiceQuestionSheet> {
  final AudioRecorder _recorder = AudioRecorder();
  final RealtimeAsrClient _asr = RealtimeAsrClient();
  StreamSubscription? _audioSub;
  StreamSubscription? _textSub;
  StreamSubscription? _errorSub;
  String? _recordingId;
  String _transcript = '';
  String _status = '准备麦克风…';
  bool _busy = false;
  bool _finished = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // 先展示说明与授权，不在弹层打开时直接请求麦克风。
    WidgetsBinding.instance.addPostFrameCallback((_) => _startWithConsent());
  }

  /// 用户完成语音提问专属授权后才创建录音和采集。
  Future<void> _startWithConsent() async {
    if (!mounted) return;
    final consent = await showRecordingConsentDialog(
      context,
      voiceQuestion: true,
    );
    if (consent == null) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    if (!consent.aiProcessingConfirmed) {
      if (mounted) {
        setState(() {
          _finished = true;
          _status = '未同意 AI 语音识别，无法使用语音提问';
          _error = '可改用文字输入；本次没有创建录音或打开麦克风。';
        });
      }
      return;
    }
    await _start();
  }

  @override
  void dispose() {
    _audioSub?.cancel();
    _textSub?.cancel();
    _errorSub?.cancel();
    _recorder.dispose();
    _asr.close();
    super.dispose();
  }

  /// 创建 realtime 录音会话、请求权限并开始 PCM 采集。
  Future<void> _start() async {
    try {
      if (!await _recorder.hasPermission()) {
        throw const ApiException(
          code: 'MIC_DENIED',
          message: '没有麦克风权限，请在系统设置中允许录音',
        );
      }
      final id = await ref
          .read(recordingRepositoryProvider)
          .startRecording(
            clientRecordingId: 'voice_${DateTime.now().microsecondsSinceEpoch}',
            startedAt: DateTime.now(),
            asrMode: 'realtime',
            purpose: 'voice_question',
            participantsConfirmed: true,
            uploadConfirmed: true,
            aiProcessingConfirmed: true,
            privacyVersion: kCurrentPrivacyVersion,
            consentScopeVersion: kRecordingConsentScopeVersion,
          );
      _recordingId = id;
      final token = await ref.read(tokenStoreProvider).readAccess();
      if (token == null) {
        throw const ApiException(code: 'NO_SESSION', message: '登录已失效，请重新登录');
      }
      await _asr.connect(recordingId: id, accessToken: token);
      _textSub = _asr.transcripts.listen((item) {
        if (!mounted) return;
        setState(() {
          if (item.definite) {
            _transcript = '$_transcript${item.text}'.trim();
          } else if (_transcript.isEmpty) {
            _status = item.text;
          }
        });
      });
      _errorSub = _asr.errors.listen((message) {
        if (mounted) setState(() => _error = message);
      });
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          autoGain: true,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      _audioSub = stream.listen(_asr.sendPcm);
      if (mounted) setState(() => _status = '正在听，说完后点击停止');
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = apiErrorMessage(error);
          _status = '无法开始语音输入';
        });
      }
    }
  }

  /// 停止采集和识别，并结束对应录音会话。
  Future<void> _stop() async {
    if (_busy || _finished) return;
    setState(() {
      _busy = true;
      _status = '正在整理识别结果…';
    });
    try {
      await _audioSub?.cancel();
      await _recorder.stop();
      await _asr.stop();
      final id = _recordingId;
      if (id != null) {
        await ref.read(recordingRepositoryProvider).stopRecording(id, 0);
      }
      // 给最终分句一个短暂到达时间；真实长句由 definite 结果持续追加。
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      setState(() {
        _finished = true;
        _status = _transcript.isEmpty ? '没有听清，可以重试或改用文字' : '识别完成';
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Gap.xl,
        Gap.md,
        Gap.xl,
        Gap.xl + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              XueweiAvatar(size: 40, label: '学'),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Text(
                  '语音问学委',
                  style: AppText.headline.copyWith(color: c.ink),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: LineIcon(AppIcons.x, color: c.pencil),
              ),
            ],
          ),
          const SizedBox(height: Gap.xl),
          Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _error == null ? c.blueWash : c.redWash,
              ),
              child: LineIcon(
                AppIcons.record,
                size: 34,
                color: _error == null ? c.blue : c.red,
              ),
            ),
          ),
          const SizedBox(height: Gap.lg),
          Center(
            child: Text(
              _status,
              style: AppText.bodyStrong.copyWith(color: c.ink),
            ),
          ),
          if (_transcript.isNotEmpty) ...<Widget>[
            const SizedBox(height: Gap.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Gap.lg),
              decoration: BoxDecoration(
                color: c.paperSunken,
                borderRadius: Radii.cardBr,
              ),
              child: Text(
                _transcript,
                style: AppText.body.copyWith(color: c.ink, height: 1.6),
              ),
            ),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: Gap.md),
            Text(_error!, style: AppText.caption.copyWith(color: c.red)),
          ],
          const SizedBox(height: Gap.xl),
          if (!_finished)
            PrimaryButton(
              label: _busy ? '识别中…' : '说完了',
              loading: _busy,
              onTap: _busy ? null : _stop,
            )
          else
            PrimaryButton(
              label: '发送给学委',
              icon: AppIcons.send,
              onTap: _transcript.trim().isEmpty
                  ? null
                  : () {
                      Navigator.pop(context);
                      widget.onQuestion(_transcript.trim());
                    },
            ),
          if (_finished) ...<Widget>[
            const SizedBox(height: Gap.sm),
            SecondaryButton(
              label: '重新说一次',
              onTap: () => Navigator.pop(context),
            ),
          ],
        ],
      ),
    );
  }
}
