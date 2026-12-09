/// 录音前的场景授权对话框与 AI 处理补确认。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/providers.dart';
import '../../data/remote/api_client.dart';
import '../../domain/legal.dart';

/// 一次录音的用户场景选择。
class RecordingConsentResult {
  const RecordingConsentResult({required this.aiProcessingConfirmed});

  /// 是否同意语音识别与 AI 纪要；false 时仅保存原音。
  final bool aiProcessingConfirmed;
}

/// 显示录音前授权框；用户取消或必选项未勾选时返回 null。
Future<RecordingConsentResult?> showRecordingConsentDialog(
  BuildContext context, {
  required bool voiceQuestion,
}) {
  return showDialog<RecordingConsentResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RecordingConsentDialog(voiceQuestion: voiceQuestion),
  );
}

/// 录音前三项确认，前两项必选，AI 处理可由用户拒绝。
class _RecordingConsentDialog extends StatefulWidget {
  const _RecordingConsentDialog({required this.voiceQuestion});

  /// 是否为语音提问；语音提问使用仅包含本人声音的参与者文案。
  final bool voiceQuestion;

  @override
  State<_RecordingConsentDialog> createState() =>
      _RecordingConsentDialogState();
}

class _RecordingConsentDialogState extends State<_RecordingConsentDialog> {
  bool _participants = false;
  bool _upload = false;
  bool _ai = false;

  /// 前两项是录音与上传的必要条件；第三项不阻断纯录音。
  bool get _canConfirm => _participants && _upload;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return AlertDialog(
      backgroundColor: c.paperElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: Radii.sheetBr),
      titlePadding: const EdgeInsets.fromLTRB(Gap.xl, Gap.xl, Gap.xl, Gap.md),
      contentPadding: const EdgeInsets.symmetric(horizontal: Gap.xl),
      actionsPadding: const EdgeInsets.fromLTRB(Gap.xl, Gap.md, Gap.xl, Gap.xl),
      title: Row(
        children: <Widget>[
          LineIcon(AppIcons.shield, color: c.blue, size: IconSize.md),
          const SizedBox(width: Gap.sm),
          Expanded(
            child: Text(
              '开始录音前，请确认',
              style: AppText.headline.copyWith(color: c.ink),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.voiceQuestion
                  ? '语音提问也会创建录音记录。请确认以下事项：'
                  : '请确认已尊重老师和同学的知情与隐私：',
              style: AppText.caption.copyWith(color: c.pencil, height: 1.6),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => context.push(
                  '/legal/documents/${LegalDocumentType.privacy.apiValue}',
                ),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('查看完整《隐私政策》'),
              ),
            ),
            const SizedBox(height: Gap.xs),
            _ConsentCheck(
              value: _participants,
              required: true,
              text: widget.voiceQuestion
                  ? '这段语音仅包含我的声音，或我已取得其他参与者同意'
                  : '已取得必要许可，或课堂规则允许录音',
              onChanged: (value) => setState(() => _participants = value),
            ),
            _ConsentCheck(
              value: _upload,
              required: true,
              text: '同意上传并保存录音原音',
              onChanged: (value) => setState(() => _upload = value),
            ),
            _ConsentCheck(
              value: _ai,
              required: false,
              text: '同意用于语音识别和 AI 纪要（可选项；不勾选则仅录音）',
              onChanged: (value) => setState(() => _ai = value),
            ),
            if (!_ai) ...<Widget>[
              const SizedBox(height: Gap.xs),
              Text(
                '不勾选 AI 处理仍可录音；之后转写或生成纪要时，会再次征求你的同意。',
                style: AppText.caption.copyWith(
                  color: c.pencilFaint,
                  height: 1.5,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: SecondaryButton(
                label: '取消',
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: PrimaryButton(
                label: '确认并继续',
                onTap: _canConfirm
                    ? () => Navigator.of(
                        context,
                      ).pop(RecordingConsentResult(aiProcessingConfirmed: _ai))
                    : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 单个授权勾选项，必选标记与可选说明分开呈现。
class _ConsentCheck extends StatelessWidget {
  const _ConsentCheck({
    required this.value,
    required this.required,
    required this.text,
    required this.onChanged,
  });

  final bool value;
  final bool required;
  final String text;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Pressable(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Gap.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Checkbox(
              value: value,
              onChanged: (next) => onChanged(next ?? false),
              activeColor: c.blue,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: Gap.sm),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Text.rich(
                  TextSpan(
                    text: text,
                    style: AppText.bodySm.copyWith(
                      color: c.inkSoft,
                      height: 1.55,
                    ),
                    children: <InlineSpan>[
                      if (required)
                        TextSpan(
                          text: '（必选）',
                          style: AppText.caption.copyWith(color: c.red),
                        )
                      else
                        TextSpan(
                          text: '（可选）',
                          style: AppText.caption.copyWith(color: c.pencil),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 执行转写/AI 操作；仅在 AI_CONSENT_REQUIRED 时征求一次补授权并重试。
///
/// 用户取消时继续抛出原始错误，由调用方展示真实状态；其他错误不弹窗。
Future<T> runWithAiConsentRetry<T>({
  required BuildContext context,
  required WidgetRef ref,
  required String recordingId,
  required Future<T> Function() action,
}) async {
  try {
    return await action();
  } on Object catch (error) {
    if (apiErrorCode(error) != 'AI_CONSENT_REQUIRED' || !context.mounted) {
      rethrow;
    }
    final allowed = await ensureAiProcessingConsent(
      context,
      ref,
      recordingId: recordingId,
      error: error,
    );
    if (!allowed) rethrow;
    return action();
  }
}

/// 出现 AI_CONSENT_REQUIRED 时解释用途，并在用户明确同意后补授权、重试。
///
/// 返回 true 表示可以重试；用户取消或授权失败时返回 false。
Future<bool> ensureAiProcessingConsent(
  BuildContext context,
  WidgetRef ref, {
  required String recordingId,
  required Object error,
}) async {
  if (apiErrorCode(error) != 'AI_CONSENT_REQUIRED') return false;
  final c = XueweiColors.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: c.paperElevated,
      title: const Text('允许 AI 处理这段录音？'),
      content: const Text(
        '你之前未同意 AI 处理，因此转写或 AI 纪要暂时无法继续。'
        '同意后，这段录音及其文字将用于语音识别和 AI 纪要生成。你也可以取消，仅保留录音。',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('暂不允许'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('同意并继续'),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  if (!context.mounted) return false;

  try {
    await ref
        .read(recordingRepositoryProvider)
        .confirmAiProcessing(recordingId);
    return true;
  } on Object catch (consentError) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('AI 授权提交失败：${apiErrorMessage(consentError)}')),
      );
    }
    rethrow;
  }
}
