/// 系统分享与文件打开的统一入口。
///
/// 只分享已下载到本机的文件或用户主动分享的文字，不生成公开链接；
/// Android 的文件授权由 share_plus / open_filex 通过 FileProvider 处理。
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/app_typography.dart';
import '../widgets/buttons.dart';

/// 分享单个本地文件；文件不存在时直接给出可读错误。
Future<void> shareLocalFile(
  BuildContext context, {
  required String path,
  required String fileName,
  String? text,
  String? mimeType,
}) async {
  if (!await File(path).exists()) {
    if (context.mounted) {
      _showMessage(context, '文件还没下载完成，请重试');
    }
    return;
  }
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(path, mimeType: mimeType, name: fileName)],
        fileNameOverrides: <String>[fileName],
        text: text,
        subject: fileName,
        title: '分享给同学',
      ),
    );
  } on Object {
    if (context.mounted) _showMessage(context, '分享失败，请稍后重试');
  }
}

/// 分享纯文本，适用于课堂纪要和原文。
Future<void> shareText(
  BuildContext context, {
  required String text,
  required String title,
}) async {
  try {
    await SharePlus.instance.share(ShareParams(text: text, subject: title));
  } on Object {
    if (context.mounted) _showMessage(context, '分享失败，请稍后重试');
  }
}

/// 分享含录音/课件等隐私内容前确认；用户取消时不调起系统分享。
Future<bool> confirmFileShare(
  BuildContext context, {
  required String title,
  required String fileName,
  required bool containsRecording,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(fileName, style: AppText.bodyStrong),
          const SizedBox(height: Gap.sm),
          Text(
            containsRecording
                ? '录音可能包含老师和同学的声音。分享后，接收者可以播放、保存或继续转发，请确认已获得必要许可。'
                : '分享后，接收者可以查看、保存或转发这份资料。请确认内容可以分享。',
            style: AppText.bodySm.copyWith(color: XueweiColors.of(ctx).pencil),
          ),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(Gap.xl, Gap.md, Gap.xl, Gap.xl),
      actions: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: SecondaryButton(
                label: '取消',
                onTap: () => Navigator.pop(ctx, false),
              ),
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: PrimaryButton(
                label: '继续分享',
                onTap: () => Navigator.pop(ctx, true),
              ),
            ),
          ],
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// 用手机上的第三方应用打开；仅用于 App 内暂不支持的 Office 等格式。
Future<void> openWithExternalApp(
  BuildContext context, {
  required String path,
}) async {
  final result = await OpenFilex.open(path);
  if (result.type != ResultType.done && context.mounted) {
    _showMessage(context, '没有可打开此文件的应用');
  }
}

/// 显示轻提示，不向用户暴露分享插件的原始异常。
void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
