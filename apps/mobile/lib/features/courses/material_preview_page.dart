/// 课件应用内预览。
///
/// 支持 PDF、图片、文本和 Markdown；其他格式提供系统应用打开入口。
/// 所有文件都先通过鉴权接口下载到 App 临时目录，不使用公开下载链接。
library;

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';

import '../../core/files/file_share.dart';
import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../data/remote/api_client.dart';
import '../../domain/material.dart';

/// 课件预览页
class MaterialPreviewPage extends ConsumerStatefulWidget {
  const MaterialPreviewPage({super.key, required this.material});

  final CourseMaterial material;

  @override
  ConsumerState<MaterialPreviewPage> createState() =>
      _MaterialPreviewPageState();
}

class _MaterialPreviewPageState extends ConsumerState<MaterialPreviewPage> {
  String? _path;
  String? _text;
  Object? _error;
  bool _loading = true;

  /// 下载并按文件类型准备预览内容。
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final path = await ref
          .read(materialRepositoryProvider)
          .download(widget.material);
      if (!mounted) return;
      final kind = materialPreviewKind(widget.material.name);
      String? text;
      if (kind == MaterialViewKind.text) {
        final bytes = await File(path).readAsBytes();
        text = utf8.decode(bytes, allowMalformed: true);
      }
      setState(() {
        _path = path;
        _text = text;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  /// 分享已下载的原文件；分享前提示隐私风险。
  Future<void> _share() async {
    final path = _path;
    if (path == null) return;
    final confirmed = await confirmFileShare(
      context,
      title: '分享课件',
      fileName: widget.material.name,
      containsRecording: false,
    );
    if (!confirmed || !mounted) return;
    await shareLocalFile(
      context,
      path: path,
      fileName: widget.material.name,
      mimeType: widget.material.contentType,
    );
  }

  /// 用系统应用打开当前文件，作为 Office 等格式的兜底。
  Future<void> _openExternal() async {
    final path = _path;
    if (path == null) return;
    await openWithExternalApp(context, path: path);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final kind = materialPreviewKind(widget.material.name);

    return Scaffold(
      backgroundColor: kind == MaterialViewKind.pdf
          ? const Color(0xFFE9E7E1)
          : c.paper,
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(
          widget.material.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppText.cardTitle.copyWith(color: c.ink),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '分享课件',
            onPressed: _loading || _error != null ? null : _share,
            icon: LineIcon(AppIcons.share, color: c.ink),
          ),
          PopupMenuButton<String>(
            tooltip: '更多打开方式',
            onSelected: (value) {
              if (value == 'external') _openExternal();
            },
            itemBuilder: (context) => const <PopupMenuEntry<String>>[
              PopupMenuItem<String>(value: 'external', child: Text('用其他应用打开')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const _PreviewLoading()
            : _error != null
            ? _PreviewError(message: apiErrorMessage(_error!), onRetry: _load)
            : _buildContent(kind),
      ),
      bottomNavigationBar: kind == MaterialViewKind.unsupported
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Gap.page,
                  Gap.sm,
                  Gap.page,
                  Gap.md,
                ),
                child: PrimaryButton(
                  label: '用其他应用打开',
                  icon: AppIcons.externalOpen,
                  onTap: _openExternal,
                ),
              ),
            )
          : null,
    );
  }

  /// 根据类型生成只读预览；PDF 自身支持缩放和翻页。
  Widget _buildContent(MaterialViewKind kind) {
    final path = _path;
    if (path == null) return const SizedBox.shrink();

    switch (kind) {
      case MaterialViewKind.pdf:
        return PDFView(
          filePath: path,
          enableSwipe: true,
          swipeHorizontal: false,
          autoSpacing: true,
          pageFling: true,
          fitPolicy: FitPolicy.WIDTH,
          backgroundColor: const Color(0xFFE9E7E1),
          onError: (error) {
            if (mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('PDF 打开失败：$error')));
            }
          },
        );
      case MaterialViewKind.image:
        return InteractiveViewer(
          minScale: 0.8,
          maxScale: 5,
          child: Center(
            child: Image.file(
              File(path),
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) =>
                  const _UnsupportedPreview(),
            ),
          ),
        );
      case MaterialViewKind.text:
        return _TextViewer(text: _text ?? '');
      case MaterialViewKind.unsupported:
        return const _UnsupportedPreview();
    }
  }
}

/// 课件预览类型；只按扩展名决定渲染方式，避免把 Office 文件误当文本。
enum MaterialViewKind { pdf, image, text, unsupported }

/// 根据文件名扩展名判断 App 内预览能力。
MaterialViewKind materialPreviewKind(String fileName) {
  final extension = fileName.contains('.')
      ? fileName.split('.').last.toLowerCase()
      : '';
  return switch (extension) {
    'pdf' => MaterialViewKind.pdf,
    'png' || 'jpg' || 'jpeg' || 'webp' || 'gif' => MaterialViewKind.image,
    'txt' || 'md' || 'markdown' || 'csv' || 'json' => MaterialViewKind.text,
    _ => MaterialViewKind.unsupported,
  };
}

/// 文本/Markdown 只读视图；识别常用标题、列表和引用，不执行 HTML 或脚本。
class _TextViewer extends StatelessWidget {
  const _TextViewer({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');

    return Scrollbar(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.xl, Gap.lg, Gap.xl, Gap.xxxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (final line in lines) _buildLine(context, line),
          ],
        ),
      ),
    );
  }

  /// 将一行常见 Markdown 映射为原生文字样式；无法识别的行按正文显示。
  Widget _buildLine(BuildContext context, String rawLine) {
    final c = XueweiColors.of(context);
    final line = rawLine.trimRight();
    if (line.trim().isEmpty) return const SizedBox(height: Gap.md);

    final heading = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(line);
    if (heading != null) {
      final level = heading.group(1)!.length;
      final style = switch (level) {
        1 => AppText.title,
        2 => AppText.headline,
        _ => AppText.cardTitle,
      };
      return Padding(
        padding: EdgeInsets.only(top: level == 1 ? 0 : Gap.lg, bottom: Gap.sm),
        child: Text(
          _plainInline(heading.group(2)!),
          style: style.copyWith(color: c.ink),
        ),
      );
    }

    final bullet = RegExp(r'^\s*[-*+]\s+(.+)$').firstMatch(line);
    if (bullet != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: Gap.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 9, right: Gap.sm),
              child: Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: c.blue,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Expanded(
              child: SelectableText(
                _plainInline(bullet.group(1)!),
                style: AppText.body.copyWith(color: c.inkSoft, height: 1.65),
              ),
            ),
          ],
        ),
      );
    }

    final quote = RegExp(r'^>\s?(.+)$').firstMatch(line);
    if (quote != null) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: Gap.sm),
        padding: const EdgeInsets.all(Gap.md),
        decoration: BoxDecoration(
          color: c.paperSunken,
          borderRadius: Radii.controlBr,
        ),
        child: SelectableText(
          _plainInline(quote.group(1)!),
          style: AppText.bodySm.copyWith(color: c.pencil, height: 1.6),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: SelectableText(
        _plainInline(line),
        style: AppText.body.copyWith(color: c.inkSoft, height: 1.7),
      ),
    );
  }

  /// 去掉常见行内 Markdown 标记，保留公式和文字本身。
  String _plainInline(String text) {
    return text
        .replaceAll(RegExp(r'\*\*(.+?)\*\*'), r'$1')
        .replaceAll(RegExp(r'`([^`]+)`'), r'$1')
        .replaceAll(RegExp(r'\[([^\]]+)\]\([^)]+\)'), r'$1');
  }
}

/// 首次下载和解析时的加载态。
class _PreviewLoading extends StatelessWidget {
  const _PreviewLoading();

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          CircularProgressIndicator(color: c.blue),
          const SizedBox(height: Gap.md),
          Text('正在打开文件…', style: AppText.bodySm.copyWith(color: c.pencil)),
        ],
      ),
    );
  }
}

/// 下载失败时保留重试入口。
class _PreviewError extends StatelessWidget {
  const _PreviewError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: AppIcons.circleAlert,
      title: '文件打开失败',
      description: message,
      actionLabel: '重试',
      onAction: onRetry,
    );
  }
}

/// App 内暂不支持的格式；明确告知可使用外部应用，不显示空白页。
class _UnsupportedPreview extends StatelessWidget {
  const _UnsupportedPreview();

  @override
  Widget build(BuildContext context) {
    return const EmptyState(
      icon: AppIcons.file,
      title: '暂不支持预览此格式',
      description: '可以用手机上的 WPS、Office 或其他应用打开。',
    );
  }
}
