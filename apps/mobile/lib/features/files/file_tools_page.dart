/// 文件工具箱：所有处理能力按使用场景展示，不占用首页一级入口。
///
/// 图片转 PDF、PDF 合并/拆分和 OCR 已接入真实异步任务；
/// 扫描增强、压缩和 Office 转换尚无后端契约，继续显示“准备中”。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../domain/file_tool.dart';

/// 尚未接入任务接口的工具；已接入能力直接使用 [FileOperation]。
enum PendingFileTool {
  scan(title: '扫描成 PDF', subtitle: '拍摄纸质资料，整理成清晰 PDF', icon: AppIcons.scan),
  compressPdf(
    title: 'PDF 压缩',
    subtitle: '减小文件体积，便于上传和分享',
    icon: AppIcons.archive,
  ),
  convert(
    title: '文档格式转换',
    subtitle: 'Word、PPT、Excel 与 PDF 互转',
    icon: AppIcons.refresh,
  );

  const PendingFileTool({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String title;
  final String subtitle;
  final IconData icon;
}

/// 文件工具汇总页。
class FileToolsPage extends ConsumerWidget {
  const FileToolsPage({super.key, this.courseId, this.courseName});

  /// 从课程进入时保留课程上下文，处理结果可选择加入该课程资料。
  final String? courseId;
  final String? courseName;

  /// 打开已接入工具的上传页；课程上下文通过查询参数继续传递。
  void _openOperation(BuildContext context, FileOperation operation) {
    final query = courseId == null ? '' : '?courseId=$courseId';
    context.push('/file-tools/new/${operation.apiValue}$query');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recentJobs = ref.watch(recentFileJobsProvider).value ?? const [];

    return DetailScaffold(
      title: '文件工具',
      subtitle: courseName ?? '处理后的文件可保存到课件或直接分享',
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AppCard(
              elevated: false,
              color: cBlueWash(context),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  LineIcon(AppIcons.shield, size: 18, color: cOf(context).blue),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: Text(
                      '文件仅你本人可见。处理结果不会自动进入课程资料库，'
                      '只有你选择“加入课件”后才会用于解析和问答。',
                      style: AppText.caption.copyWith(
                        color: cOf(context).inkSoft,
                        height: 1.55,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (recentJobs.isNotEmpty) ...<Widget>[
              const SizedBox(height: Gap.xl),
              SectionHeader(title: '最近任务', padding: EdgeInsets.zero),
              for (final job in recentJobs.take(3))
                _RecentJobCard(
                  job: job,
                  onTap: () => context.push(
                    '/file-tools/jobs/${job.id}'
                    '?operation=${job.operation.apiValue}'
                    '${courseId == null ? '' : '&courseId=$courseId'}',
                  ),
                ),
            ],
            const SizedBox(height: Gap.xl),
            SectionHeader(title: '资料整理', padding: EdgeInsets.zero),
            const SizedBox(height: Gap.sm),
            _OperationCard(
              operation: FileOperation.imageToPdf,
              icon: AppIcons.image,
              onTap: () => _openOperation(context, FileOperation.imageToPdf),
            ),
            _PendingToolCard(tool: PendingFileTool.scan),
            _OperationCard(
              operation: FileOperation.ocr,
              icon: AppIcons.doc,
              onTap: () => _openOperation(context, FileOperation.ocr),
            ),
            const SizedBox(height: Gap.lg),
            SectionHeader(title: 'PDF 处理', padding: EdgeInsets.zero),
            const SizedBox(height: Gap.sm),
            _OperationCard(
              operation: FileOperation.pdfMerge,
              icon: AppIcons.files,
              onTap: () => _openOperation(context, FileOperation.pdfMerge),
            ),
            _OperationCard(
              operation: FileOperation.pdfSplit,
              icon: AppIcons.scissors,
              onTap: () => _openOperation(context, FileOperation.pdfSplit),
            ),
            _PendingToolCard(tool: PendingFileTool.compressPdf),
            const SizedBox(height: Gap.lg),
            SectionHeader(title: '格式转换', padding: EdgeInsets.zero),
            const SizedBox(height: Gap.sm),
            _PendingToolCard(tool: PendingFileTool.convert),
          ],
        ),
      ),
    );
  }
}

/// 最近任务 Provider；进入页面时读取，失败不阻塞工具列表。
final recentFileJobsProvider = FutureProvider<List<FileJob>>((ref) {
  return ref.watch(fileToolRepositoryProvider).listRecentJobs();
});

/// 获取当前主题钢笔蓝浅底，避免在多处重复透明度配置。
Color cBlueWash(BuildContext context) =>
    XueweiColors.of(context).blueWash.withValues(alpha: 0.55);

/// 获取当前主题颜色。
XueweiColors cOf(BuildContext context) => XueweiColors.of(context);

/// 已接入后端的工具卡片。
class _OperationCard extends StatelessWidget {
  const _OperationCard({
    required this.operation,
    required this.icon,
    required this.onTap,
  });

  final FileOperation operation;
  final IconData icon;
  final VoidCallback onTap;

  String get _subtitle => switch (operation) {
    FileOperation.imageToPdf => '把多张图片按顺序合成一份 PDF',
    FileOperation.pdfMerge => '把多份课件或资料合并成一份',
    FileOperation.pdfSplit => '按页码范围提取需要的部分',
    FileOperation.ocr => '识别图片或 PDF 中的文字，结果保存为文本',
  };

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return _ToolCard(
      title: operation.label,
      subtitle: _subtitle,
      icon: icon,
      onTap: onTap,
      trailing: AppTag('可用', tone: TagTone.green),
      color: c,
    );
  }
}

/// 尚未接通处理服务的工具卡片。
class _PendingToolCard extends StatelessWidget {
  const _PendingToolCard({required this.tool});

  final PendingFileTool tool;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return _ToolCard(
      title: tool.title,
      subtitle: tool.subtitle,
      icon: tool.icon,
      color: c,
      trailing: const AppTag('准备中'),
      onTap: () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${tool.title}的处理服务尚未接入，暂时不会生成结果文件')),
        );
      },
    );
  }
}

/// 工具卡片统一布局。
class _ToolCard extends StatelessWidget {
  const _ToolCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    required this.color,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final XueweiColors color;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.md,
        ),
        onTap: onTap,
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.blueWash.withValues(alpha: 0.65),
                borderRadius: Radii.controlBr,
              ),
              child: Center(child: LineIcon(icon, size: 20, color: color.blue)),
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: AppText.bodyStrong.copyWith(color: color.ink),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: color.pencil),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.sm),
            trailing,
            const SizedBox(width: Gap.xs),
            LineIcon(AppIcons.chevronRight, size: 17, color: color.pencilFaint),
          ],
        ),
      ),
    );
  }
}

/// 最近任务摘要；失败任务显示真实错误状态，不显示虚构进度。
class _RecentJobCard extends StatelessWidget {
  const _RecentJobCard({required this.job, required this.onTap});

  final FileJob job;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.md,
        ),
        onTap: onTap,
        child: Row(
          children: <Widget>[
            LineIcon(
              job.status.isSucceeded ? AppIcons.check : AppIcons.clock,
              size: 19,
              color: job.status == FileJobStatus.failed ? c.red : c.blue,
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Text(
                job.resultName ?? job.operation.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodySm.copyWith(color: c.ink),
              ),
            ),
            const SizedBox(width: Gap.sm),
            Text(
              job.status.label,
              style: AppText.caption.copyWith(
                color: job.status == FileJobStatus.failed ? c.red : c.pencil,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
