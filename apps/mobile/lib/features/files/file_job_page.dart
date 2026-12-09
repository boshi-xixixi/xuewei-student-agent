/// 文件任务进度与结果页：轮询真实状态，成功后可预览、分享或加入课程资料。
library;

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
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
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../domain/file_tool.dart';
import '../courses/material_preview_page.dart';

/// 文件任务进度页。
class FileJobPage extends ConsumerStatefulWidget {
  const FileJobPage({
    super.key,
    required this.jobId,
    this.initialOperation,
    this.courseId,
  });

  final String jobId;
  final FileOperation? initialOperation;

  /// 从课程详情进入时保留课程上下文，方便导入结果。
  final String? courseId;

  @override
  ConsumerState<FileJobPage> createState() => _FileJobPageState();
}

class _FileJobPageState extends ConsumerState<FileJobPage> {
  FileJob? _job;
  String? _error;
  Timer? _pollTimer;
  bool _busy = false;
  bool _imported = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  /// 立即查询一次，并在任务未结束时每 2 秒轮询。
  Future<void> _load() async {
    try {
      final job = await ref
          .read(fileToolRepositoryProvider)
          .getJob(widget.jobId);
      if (!mounted) return;
      setState(() {
        _job = job;
        _error = null;
      });
      _schedulePolling(job);
    } on Object catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    }
  }

  /// 仅排队/处理中继续轮询；页面离开时 Timer 会被取消。
  void _schedulePolling(FileJob job) {
    _pollTimer?.cancel();
    if (!job.status.isRunning) return;
    _pollTimer = Timer(const Duration(seconds: 2), _load);
  }

  /// 下载结果并调起系统分享，不上传到任何第三方。
  Future<void> _share() async {
    final job = _job;
    if (job == null || !job.status.isSucceeded || _busy) return;
    final confirmed = await confirmFileShare(
      context,
      title: '分享处理后的文件',
      fileName: job.resultName ?? job.operation.label,
      containsRecording: false,
    );
    if (!confirmed || !mounted) return;

    setState(() => _busy = true);
    try {
      final path = await ref
          .read(fileToolRepositoryProvider)
          .downloadResult(job);
      if (!mounted) return;
      await shareLocalFile(
        context,
        path: path,
        fileName: job.resultName ?? '${job.operation.apiValue}.pdf',
        mimeType: job.resultContentType,
      );
    } on Object catch (error) {
      if (mounted) _toast(apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 下载后用应用内预览打开；文本 OCR 结果也可直接查看。
  Future<void> _preview() async {
    final job = _job;
    if (job == null || !job.status.isSucceeded || _busy) return;
    setState(() => _busy = true);
    try {
      final path = await ref
          .read(fileToolRepositoryProvider)
          .downloadResult(job);
      final name = job.resultName ?? '${job.operation.label}.pdf';
      if (!mounted) return;
      final kind = materialPreviewKind(name);
      if (kind == MaterialViewKind.unsupported) {
        await openWithExternalApp(context, path: path);
      } else {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _DownloadedFilePreviewPage(path: path, name: name),
          ),
        );
      }
    } on Object catch (error) {
      if (mounted) _toast(apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 将 PDF/OCR 文本加入当前课程资料，并刷新课程详情列表。
  Future<void> _importToCourse() async {
    final job = _job;
    final courseId = widget.courseId;
    if (job == null || courseId == null || _busy || _imported) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(fileToolRepositoryProvider)
          .importToCourse(job: job, courseId: courseId);
      ref.invalidate(materialsProvider(courseId));
      if (!mounted) return;
      setState(() => _imported = true);
      _toast('已加入课程资料，解析完成后可用于课件问答');
    } on Object catch (error) {
      if (mounted) _toast(apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 显示轻提示。
  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final job = _job;
    final title =
        job?.operation.label ?? widget.initialOperation?.label ?? '文件处理';

    return DetailScaffold(
      title: title,
      subtitle: '结果仅你可见，临时文件默认保留 24 小时',
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          children: <Widget>[
            AppCard(
              child: Column(
                children: <Widget>[
                  _StatusVisual(job: job, error: _error),
                  const SizedBox(height: Gap.lg),
                  Text(
                    _statusTitle(job),
                    textAlign: TextAlign.center,
                    style: AppText.headline.copyWith(color: c.ink),
                  ),
                  const SizedBox(height: Gap.sm),
                  Text(
                    _statusDescription(job),
                    textAlign: TextAlign.center,
                    style: AppText.bodySm.copyWith(
                      color: c.pencil,
                      height: 1.55,
                    ),
                  ),
                  if ((job?.pageCount ?? 0) > 0) ...<Widget>[
                    const SizedBox(height: Gap.md),
                    AppTag('${job!.pageCount} 页', tone: TagTone.blue),
                  ],
                  if (job?.status == FileJobStatus.failed &&
                      (job?.errorMessage?.isNotEmpty ?? false)) ...<Widget>[
                    const SizedBox(height: Gap.md),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(Gap.md),
                      decoration: BoxDecoration(
                        color: c.redWash.withValues(alpha: 0.6),
                        borderRadius: Radii.controlBr,
                      ),
                      child: Text(
                        job!.errorMessage!,
                        style: AppText.caption.copyWith(color: c.red),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: Gap.xl),
            if (job?.status.isRunning ?? false)
              PrimaryButton(
                label: '后台处理中，返回文件工具',
                icon: AppIcons.arrowLeft,
                onTap: () => context.pop(),
              )
            else if (job?.status.isSucceeded ?? false) ...<Widget>[
              PrimaryButton(
                label: _busy ? '正在下载…' : '预览结果',
                icon: AppIcons.doc,
                loading: _busy,
                onTap: _busy ? null : _preview,
              ),
              const SizedBox(height: Gap.md),
              SecondaryButton(
                label: '分享文件',
                icon: AppIcons.share,
                onTap: _busy ? null : _share,
              ),
              if (widget.courseId != null) ...<Widget>[
                const SizedBox(height: Gap.md),
                GhostButton(
                  label: _imported ? '已加入课程资料' : '加入当前课程资料',
                  icon: AppIcons.plus,
                  color: _imported ? c.green : c.blue,
                  onTap: _imported || _busy ? null : _importToCourse,
                ),
              ],
            ] else if (job?.status == FileJobStatus.failed ||
                _error != null) ...<Widget>[
              PrimaryButton(
                label: '重新查询',
                icon: AppIcons.refresh,
                onTap: _load,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 根据任务状态给出简短标题。
  String _statusTitle(FileJob? job) {
    if (_error != null && job == null) return '暂时无法获取任务状态';
    return switch (job?.status) {
      FileJobStatus.queued => '正在排队',
      FileJobStatus.processing => '正在处理文件',
      FileJobStatus.succeeded => '文件处理好了',
      FileJobStatus.failed => '这次没有处理成功',
      null => '正在创建任务',
    };
  }

  /// 根据任务状态说明下一步，不展示虚假百分比。
  String _statusDescription(FileJob? job) {
    if (_error != null && job == null) return _error!;
    return switch (job?.status) {
      FileJobStatus.queued => '任务已提交，轮到后会自动开始。你可以先返回做其他事。',
      FileJobStatus.processing => '正在读取页面并生成结果，页面会每 2 秒自动刷新。',
      FileJobStatus.succeeded =>
        job?.resultName == null ? '结果文件已生成，可以预览或分享。' : job!.resultName!,
      FileJobStatus.failed => '可以根据失败原因调整文件或页码后重新提交。',
      null => '正在上传文件，请保持网络连接。',
    };
  }
}

/// 任务状态图形：旋转进度、成功勾或失败提示，不使用不确定的进度百分比。
class _StatusVisual extends StatelessWidget {
  const _StatusVisual({required this.job, required this.error});

  final FileJob? job;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final running = job?.status.isRunning ?? true;
    if (running) {
      return SizedBox(
        width: 54,
        height: 54,
        child: CircularProgressIndicator(strokeWidth: 3, color: c.blue),
      );
    }
    final succeeded = job?.status.isSucceeded ?? false;
    return Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        color: succeeded ? c.greenWash : c.redWash,
        shape: BoxShape.circle,
      ),
      child: LineIcon(
        succeeded ? AppIcons.check : AppIcons.circleAlert,
        size: 26,
        color: succeeded ? c.green : c.red,
      ),
    );
  }
}

/// 已下载结果的本地预览；复用文本/PDF/图片识别，不依赖课程资料模型。
class _DownloadedFilePreviewPage extends StatelessWidget {
  const _DownloadedFilePreviewPage({required this.path, required this.name});

  final String path;
  final String name;

  @override
  Widget build(BuildContext context) {
    final file = File(path);
    return DetailScaffold(
      title: name,
      body: FutureBuilder<String?>(
        future: materialPreviewKind(name) == MaterialViewKind.text
            ? file.readAsString()
            : Future<String?>.value(),
        builder: (context, snapshot) {
          final kind = materialPreviewKind(name);
          if (kind == MaterialViewKind.pdf) {
            return SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.78,
              child: PDFView(
                filePath: path,
                enableSwipe: true,
                autoSpacing: true,
                pageFling: true,
                fitPolicy: FitPolicy.WIDTH,
                backgroundColor: const Color(0xFFE9E7E1),
              ),
            );
          }
          if (kind == MaterialViewKind.image) {
            return InteractiveViewer(child: Image.file(file));
          }
          if (snapshot.hasData) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: Text(
                snapshot.data ?? '',
                style: AppText.body.copyWith(height: 1.7),
              ),
            );
          }
          return const Center(child: CircularProgressIndicator());
        },
      ),
    );
  }
}
