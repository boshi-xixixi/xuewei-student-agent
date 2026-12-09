/// 文件工具上传与参数确认页。
///
/// 不同操作共用文件选择、排序和提交逻辑；只有 PDF 拆分额外需要页码范围。
library;

import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../domain/file_tool.dart';

/// 上传文件并创建处理任务。
class FileToolUploadPage extends ConsumerStatefulWidget {
  const FileToolUploadPage({super.key, required this.operation, this.courseId});

  final FileOperation operation;
  final String? courseId;

  @override
  ConsumerState<FileToolUploadPage> createState() => _FileToolUploadPageState();
}

class _FileToolUploadPageState extends ConsumerState<FileToolUploadPage> {
  final List<PlatformFile> _files = <PlatformFile>[];
  final TextEditingController _pages = TextEditingController();
  bool _submitting = false;
  String? _error;

  /// 当前操作是否允许多文件。
  bool get _multiple =>
      widget.operation == FileOperation.imageToPdf ||
      widget.operation == FileOperation.pdfMerge;

  /// 当前操作接受的扩展名，与后端校验保持一致。
  List<String> get _extensions => switch (widget.operation) {
    FileOperation.imageToPdf => <String>['png', 'jpg', 'jpeg', 'webp'],
    FileOperation.pdfMerge || FileOperation.pdfSplit => <String>['pdf'],
    FileOperation.ocr => <String>['pdf', 'png', 'jpg', 'jpeg', 'webp'],
  };

  /// 选择图片或 PDF；重复选择时追加，合并/转 PDF 的顺序就是最终页面顺序。
  Future<void> _pickFiles() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: _extensions,
      allowMultiple: _multiple,
      withData: false,
    );
    if (result == null) return;
    setState(() {
      if (!_multiple) _files.clear();
      _files.addAll(result.files.where((file) => file.path != null));
      _error = null;
    });
  }

  /// 提交前检查数量和页码格式，具体文件内容由后端进一步校验。
  String? _validate() {
    if (_files.isEmpty) return '请先选择文件';
    if (widget.operation == FileOperation.pdfMerge && _files.length < 2) {
      return 'PDF 合并至少选择 2 个文件';
    }
    if (widget.operation == FileOperation.pdfSplit) {
      return validatePageSelectionInput(_pages.text);
    }
    return null;
  }

  /// 创建任务并进入进度页；使用时间戳作为本次客户端幂等键。
  Future<void> _submit() async {
    final validation = _validate();
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final job = await ref
          .read(fileToolRepositoryProvider)
          .createJob(
            operation: widget.operation,
            filePaths: _files.map((file) => file.path!).toList(),
            pages: widget.operation == FileOperation.pdfSplit
                ? _pages.text.trim()
                : null,
            clientJobId: 'mobile-${DateTime.now().microsecondsSinceEpoch}',
          );
      if (!mounted) return;
      context.pushReplacement(
        '/file-tools/jobs/${job.id}'
        '?operation=${widget.operation.apiValue}'
        '${widget.courseId == null ? '' : '&courseId=${widget.courseId}'}',
      );
    } on Object catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final isSplit = widget.operation == FileOperation.pdfSplit;

    return DetailScaffold(
      title: widget.operation.label,
      subtitle: switch (widget.operation) {
        FileOperation.imageToPdf => '支持 PNG、JPG、WebP，最多 20 张，按选择顺序合成',
        FileOperation.pdfMerge => '选择 2～10 个 PDF，合并顺序与下方列表一致',
        FileOperation.pdfSplit => '从一个 PDF 中提取指定页，生成新的 PDF',
        FileOperation.ocr => '识别一个图片或 PDF 中的文字，结果保存为文本',
      },
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AppCard(
              onTap: _submitting ? null : _pickFiles,
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  children: <Widget>[
                    LineIcon(AppIcons.upload, size: 28, color: c.blue),
                    const SizedBox(height: Gap.md),
                    Text(
                      _files.isEmpty ? '选择文件' : '继续添加文件',
                      style: AppText.bodyStrong.copyWith(color: c.blue),
                    ),
                    const SizedBox(height: Gap.xs),
                    Text(
                      _extensions.map((ext) => ext.toUpperCase()).join(' · '),
                      style: AppText.caption.copyWith(color: c.pencil),
                    ),
                  ],
                ),
              ),
            ),
            if (_files.isNotEmpty) ...<Widget>[
              const SizedBox(height: Gap.lg),
              SectionHeader(
                title: _multiple ? '处理顺序' : '已选文件',
                count: _files.length,
                padding: EdgeInsets.zero,
              ),
              for (var index = 0; index < _files.length; index++)
                _FileTile(
                  index: index,
                  file: _files[index],
                  canReorder: _multiple,
                  canMoveUp: index > 0,
                  canMoveDown: index < _files.length - 1,
                  onUp: () => setState(() {
                    final item = _files.removeAt(index);
                    _files.insert(index - 1, item);
                  }),
                  onDown: () => setState(() {
                    final item = _files.removeAt(index);
                    _files.insert(index + 1, item);
                  }),
                  onRemove: () => setState(() => _files.removeAt(index)),
                ),
            ],
            if (isSplit) ...<Widget>[
              const SizedBox(height: Gap.lg),
              Text('要提取的页码', style: AppText.bodyStrong.copyWith(color: c.ink)),
              const SizedBox(height: Gap.sm),
              TextField(
                controller: _pages,
                keyboardType: TextInputType.text,
                decoration: const InputDecoration(
                  hintText: '例如 1-3,5,8-10',
                  helperText: '页码从 1 开始，不能重复，一次最多 100 页',
                ),
              ),
            ],
            if (_error != null) ...<Widget>[
              const SizedBox(height: Gap.lg),
              Text(_error!, style: AppText.caption.copyWith(color: c.red)),
            ],
            const SizedBox(height: Gap.xxl),
            PrimaryButton(
              label: _submitting ? '正在上传…' : '开始处理',
              icon: AppIcons.sparkle,
              loading: _submitting,
              onTap: _submitting ? null : _submit,
            ),
            const SizedBox(height: Gap.md),
            Text(
              '文件会上传到你的私人存储空间，结果保留 24 小时；不会自动公开或加入课程资料。',
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(color: c.pencil),
            ),
          ],
        ),
      ),
    );
  }
}

/// 已选文件行；多文件任务提供上移、下移和移除操作。
class _FileTile extends StatelessWidget {
  const _FileTile({
    required this.index,
    required this.file,
    required this.canReorder,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onUp,
    required this.onDown,
    required this.onRemove,
  });

  final int index;
  final PlatformFile file;
  final bool canReorder;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.md,
          vertical: Gap.sm,
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 24,
              child: Text(
                '${index + 1}',
                textAlign: TextAlign.center,
                style: AppText.mono.copyWith(color: c.pencil),
              ),
            ),
            const SizedBox(width: Gap.sm),
            LineIcon(AppIcons.file, size: 18, color: c.blue),
            const SizedBox(width: Gap.sm),
            Expanded(
              child: Text(
                p.basename(file.path ?? file.name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodySm.copyWith(color: c.ink),
              ),
            ),
            if (canReorder) ...<Widget>[
              IconButton(
                tooltip: '上移',
                onPressed: canMoveUp ? onUp : null,
                icon: const LineIcon(AppIcons.chevronLeft, size: 17),
              ),
              IconButton(
                tooltip: '下移',
                onPressed: canMoveDown ? onDown : null,
                icon: const LineIcon(AppIcons.chevronRight, size: 17),
              ),
            ],
            IconButton(
              tooltip: '移除文件',
              onPressed: onRemove,
              icon: LineIcon(AppIcons.x, size: 17, color: c.pencil),
            ),
          ],
        ),
      ),
    );
  }
}
