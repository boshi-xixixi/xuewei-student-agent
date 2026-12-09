/// 课程详情：资料 / 纪要 / 待办三个分区。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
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
import '../../domain/material.dart';
import '../../domain/models.dart';

/// 课程详情页
class CourseDetailPage extends ConsumerStatefulWidget {
  const CourseDetailPage({super.key, required this.courseId});

  final String courseId;

  @override
  ConsumerState<CourseDetailPage> createState() => _CourseDetailPageState();
}

class _CourseDetailPageState extends ConsumerState<CourseDetailPage> {
  bool _busy = false;

  /// 正在重新解析的课件 id；只禁用当前课件的重试，不影响其他资料。
  final Set<String> _reparsingIds = <String>{};

  /// 仅在有课件等待解析时存在的定时器；页面销毁或全部完成后立即取消。
  Timer? _parsePollTimer;
  DateTime? _parsePollStartedAt;

  /// 超时后暂停，直到用户手动刷新或重新提交解析。
  bool _parsePollingSuppressed = false;

  /// 超时后停止自动请求，保留手动下拉刷新，避免功能关闭时无限轮询。
  static const Duration _maxParsePollDuration = Duration(minutes: 5);

  @override
  void dispose() {
    _parsePollTimer?.cancel();
    super.dispose();
  }

  /// 根据当前资料状态启停轮询，避免已完成或空列表仍持续请求。
  void _syncParsePolling(List<CourseMaterial> materials) {
    final hasPending = materials.any(
      (item) => item.parseStatus == 'parsing' || item.parseStatus == 'uploaded',
    );
    if (!hasPending) {
      _parsePollTimer?.cancel();
      _parsePollTimer = null;
      _parsePollStartedAt = null;
      _parsePollingSuppressed = false;
      return;
    }
    if (_parsePollingSuppressed || _parsePollTimer != null) return;
    _parsePollStartedAt = DateTime.now();
    _parsePollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      // 被其他页面覆盖或应用进入后台时暂停请求，回到前台后自动继续。
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final startedAt = _parsePollStartedAt;
      if (startedAt != null &&
          DateTime.now().difference(startedAt) >= _maxParsePollDuration) {
        _parsePollTimer?.cancel();
        _parsePollTimer = null;
        _parsePollingSuppressed = true;
        return;
      }
      ref.invalidate(materialsProvider(widget.courseId));
    });
  }

  /// 选择并上传一个文件；上传成功后刷新资料列表和课程页计数。
  Future<void> _upload() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: <String>[
        'pdf',
        'doc',
        'docx',
        'ppt',
        'pptx',
        'xls',
        'xlsx',
        'txt',
        'md',
        'png',
        'jpg',
        'jpeg',
        'webp',
      ],
      withData: false,
    );
    if (result == null || result.files.single.path == null) return;
    final file = result.files.single;
    setState(() => _busy = true);
    try {
      await ref
          .read(materialRepositoryProvider)
          .upload(widget.courseId, file.path!, file.name);
      ref.invalidate(materialsProvider(widget.courseId));
      if (!mounted) return;
      _toast('课件已上传，解析完成后就能提问');
    } on Object catch (error) {
      if (mounted) _toast(apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 重试解析失败或仍在排队的课件，并立即刷新真实状态。
  Future<void> _reparse(CourseMaterial material) async {
    if (_reparsingIds.contains(material.id)) return;
    setState(() {
      _reparsingIds.add(material.id);
      _parsePollingSuppressed = false;
    });
    try {
      await ref.read(materialRepositoryProvider).reparse(material);
      if (!mounted) return;
      ref.invalidate(materialsProvider(widget.courseId));
      _toast('已重新提交解析，完成后会显示“可用于问答”');
    } on Object catch (error) {
      if (mounted) _toast('重新解析失败：${apiErrorMessage(error)}');
    } finally {
      if (mounted) setState(() => _reparsingIds.remove(material.id));
    }
  }

  /// 进入应用内预览；Office 等不支持的格式可在预览页改用外部应用。
  Future<void> _open(CourseMaterial material) async {
    await context.push('/courses/${widget.courseId}/material', extra: material);
  }

  /// 下载课件原文件并调起系统分享；不会生成公开链接。
  Future<void> _share(CourseMaterial material) async {
    final confirmed = await confirmFileShare(
      context,
      title: '分享课件',
      fileName: material.name,
      containsRecording: false,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      final path = await ref
          .read(materialRepositoryProvider)
          .download(material);
      if (!mounted) return;
      await shareLocalFile(
        context,
        path: path,
        fileName: material.name,
        mimeType: material.contentType,
      );
    } on Object catch (error) {
      if (mounted) _toast(apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 删除前二次确认，避免误删课程资料。
  Future<void> _confirmDelete(CourseMaterial material) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除课件？'),
        content: Text(material.name),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(materialRepositoryProvider).delete(material);
      ref.invalidate(materialsProvider(widget.courseId));
      if (mounted) _toast('已删除');
    } on Object catch (error) {
      if (mounted) _toast(apiErrorMessage(error));
    }
  }

  /// 显示轻提示
  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// 解析状态的口语化说明；失败原因单独展示，避免长错误把文件名挤掉。
  String _materialStatus(CourseMaterial material) =>
      switch (material.parseStatus) {
        'ready' => material.chunkCount > 0 ? '解析完成，可用于问答' : '已解析，但未提取到可检索文字',
        'parsing' => '正在解析，完成后可提问',
        'failed' => '解析失败，点右侧重试',
        _ => '等待解析，可点右侧重试',
      };

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final course = ref.watch(courseMapProvider).value?[widget.courseId];
    final materials = ref.watch(materialsProvider(widget.courseId));
    final minutes = ref.watch(minutesOfCourseProvider(widget.courseId));
    final ddls = ref.watch(ddlListProvider);

    final materialItems = materials.value;
    if (materialItems != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncParsePolling(materialItems);
      });
    }

    return DetailScaffold(
      title: course?.name ?? '课程详情',
      subtitle: course == null
          ? '课件、纪要和作业'
          : '${course.teacher.isEmpty ? '老师还没填' : course.teacher}'
                ' · ${course.room.isEmpty ? '教室还没填' : course.room}',
      onRefresh: () async {
        _parsePollingSuppressed = false;
        ref.invalidate(materialsProvider(widget.courseId));
        await ref.read(materialsProvider(widget.courseId).future);
      },
      actions: <Widget>[
        if (_busy)
          const Padding(
            padding: EdgeInsets.all(14),
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else
          IconButton(
            tooltip: '上传资料',
            onPressed: _upload,
            icon: LineIcon(AppIcons.upload, color: c.ink),
          ),
      ],
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            PrimaryButton(
              label: '针对课件提问',
              icon: AppIcons.book,
              onTap: () {
                final name = course?.name ?? '这门课';
                context.push(
                  '/courses/${widget.courseId}/qa?name=${Uri.encodeComponent(name)}',
                );
              },
            ),
            const SizedBox(height: Gap.sm),
            SecondaryButton(
              label: '查看待办和通知',
              icon: AppIcons.sparkle,
              onTap: () {
                final name = course?.name ?? '这门课';
                context.push(
                  '/assistant/chat?q=${Uri.encodeComponent('$name最近有哪些待办和通知？')}',
                );
              },
            ),
            const SizedBox(height: Gap.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: SecondaryButton(
                    label: '考试',
                    icon: AppIcons.graduation,
                    onTap: () =>
                        context.push('/courses/${widget.courseId}/exams'),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: SecondaryButton(
                    label: '成绩',
                    icon: AppIcons.calculator,
                    onTap: () =>
                        context.push('/courses/${widget.courseId}/grades'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            SecondaryButton(
              label: '复习卡片',
              icon: AppIcons.book,
              onTap: () => context.push('/courses/${widget.courseId}/review'),
            ),
            const SizedBox(height: Gap.md),
            SecondaryButton(
              label: '文件工具',
              icon: AppIcons.files,
              onTap: () {
                final name = Uri.encodeComponent(course?.name ?? '这门课');
                context.push('/courses/${widget.courseId}/tools?name=$name');
              },
            ),
            const SizedBox(height: Gap.md),
            Text(
              '请确认你有权上传和使用这些资料。',
              style: AppText.caption.copyWith(color: c.pencil),
            ),
            const SizedBox(height: Gap.md),
            SectionHeader(
              title: '课件和资料',
              count: materials.value?.length,
              padding: EdgeInsets.zero,
            ),
            AsyncView<List<CourseMaterial>>(
              value: materials,
              onRetry: () => ref.invalidate(materialsProvider(widget.courseId)),
              builder: (list) {
                if (list.isEmpty) {
                  return _EmptyBlock(
                    icon: AppIcons.upload,
                    text: '暂无课件，支持 PDF、Word、PPT 和图片。',
                    actionLabel: '选择文件',
                    onAction: _busy ? null : _upload,
                  );
                }
                return Column(
                  children: <Widget>[
                    for (var i = 0; i < list.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.sm),
                        child: FadeUpIn(
                          index: i,
                          child: _MaterialTile(
                            material: list[i],
                            statusLabel: _materialStatus(list[i]),
                            busy: _busy,
                            reparsing: _reparsingIds.contains(list[i].id),
                            onOpen: () => _open(list[i]),
                            onShare: () => _share(list[i]),
                            onDelete: () => _confirmDelete(list[i]),
                            onReparse: () => _reparse(list[i]),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: Gap.xxl),
            SectionHeader(
              title: '课堂纪要',
              count: minutes.value?.length,
              padding: EdgeInsets.zero,
            ),
            AsyncView<List<Minutes>>(
              value: minutes,
              onRetry: () => ref.invalidate(minutesListProvider),
              builder: (list) {
                if (list.isEmpty) {
                  return const _EmptyBlock(icon: AppIcons.doc, text: '暂无课堂纪要。');
                }
                return Column(
                  children: <Widget>[
                    for (final item in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.sm),
                        child: AppCard(
                          onTap: () =>
                              context.push('/record/minutes/${item.id}'),
                          child: Text(item.topic),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: Gap.xxl),
            const SectionHeader(title: '相关待办', padding: EdgeInsets.zero),
            ddls.when(
              data: (list) {
                final related = list
                    .where((item) => item.courseId == widget.courseId)
                    .take(8)
                    .toList();
                if (related.isEmpty) {
                  return const _EmptyBlock(
                    icon: AppIcons.circleCheck,
                    text: '暂无相关待办。',
                  );
                }
                return Column(
                  children: <Widget>[
                    for (final ddl in related)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Gap.sm),
                        child: AppCard(
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  ddl.title,
                                  style: AppText.body.copyWith(color: c.ink),
                                ),
                              ),
                              Text(
                                ddl.remainingLabel(ref.watch(clockProvider)),
                                style: AppText.caption.copyWith(
                                  color: c.pencil,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
              loading: () => const LinearProgressIndicator(),
              error: (error, stack) =>
                  Text('作业没加载出来：${apiErrorMessage(error)}'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单个课件：状态与重试入口优先，分享和删除收进更多菜单。
class _MaterialTile extends StatelessWidget {
  const _MaterialTile({
    required this.material,
    required this.statusLabel,
    required this.busy,
    required this.reparsing,
    required this.onOpen,
    required this.onShare,
    required this.onDelete,
    required this.onReparse,
  });

  final CourseMaterial material;
  final String statusLabel;
  final bool busy;
  final bool reparsing;
  final VoidCallback onOpen;
  final VoidCallback onShare;
  final VoidCallback onDelete;
  final VoidCallback onReparse;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final failed = material.parseStatus == 'failed';
    final parsing = material.parseStatus == 'parsing';
    final waiting = material.parseStatus == 'uploaded';
    final canRetry = (failed || waiting) && !reparsing;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(Gap.md, Gap.md, Gap.xs, Gap.md),
      onTap: busy ? null : onOpen,
      child: Column(
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _FileTypeBadge(label: material.extensionLabel),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      material.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.copyWith(color: c.ink),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      material.sizeLabel,
                      style: AppText.caption.copyWith(color: c.pencilFaint),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 40,
                height: 40,
                child: PopupMenuButton<String>(
                  tooltip: '课件操作',
                  onSelected: (value) {
                    if (value == 'share') onShare();
                    if (value == 'delete') onDelete();
                  },
                  itemBuilder: (context) => const <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(value: 'share', child: Text('分享原文件')),
                    PopupMenuItem<String>(value: 'delete', child: Text('删除课件')),
                  ],
                  icon: LineIcon(AppIcons.more, size: 18, color: c.pencil),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          Row(
            children: <Widget>[
              if (parsing || reparsing || waiting)
                Padding(
                  padding: const EdgeInsets.only(right: Gap.sm),
                  child: SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: c.blue,
                    ),
                  ),
                )
              else
                LineIcon(
                  failed ? AppIcons.circleAlert : AppIcons.circleCheck,
                  size: 14,
                  color: failed
                      ? c.red
                      : material.parseStatus == 'ready'
                      ? c.green
                      : c.pencilFaint,
                ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  statusLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(
                    color: failed ? c.red : c.pencil,
                  ),
                ),
              ),
              if (canRetry)
                Semantics(
                  button: true,
                  label: '重新解析课件',
                  child: TextButton(
                    onPressed: busy ? null : onReparse,
                    style: TextButton.styleFrom(
                      foregroundColor: c.blue,
                      minimumSize: const Size(56, 36),
                      padding: const EdgeInsets.symmetric(horizontal: Gap.sm),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('重试'),
                  ),
                ),
            ],
          ),
          if (failed &&
              (material.parseError ?? '').trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: Gap.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                material.parseError!.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(color: c.pencilFaint),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 文件扩展名徽标
class _FileTypeBadge extends StatelessWidget {
  const _FileTypeBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final isPdf = label == 'PDF';
    return Container(
      width: 44,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isPdf ? c.redWash : c.blueWash,
        borderRadius: Radii.controlBr,
      ),
      child: Text(
        label.length > 4 ? label.substring(0, 4) : label,
        style: AppText.label.copyWith(
          fontSize: 9,
          color: isPdf ? c.red : c.blue,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// 课程分区空态
class _EmptyBlock extends StatelessWidget {
  const _EmptyBlock({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      elevated: false,
      color: c.paperSunken.withValues(alpha: 0.65),
      child: Column(
        children: <Widget>[
          LineIcon(icon, size: 24, color: c.pencil),
          const SizedBox(height: Gap.sm),
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppText.bodySm.copyWith(color: c.pencil, height: 1.6),
          ),
          if (actionLabel != null) ...<Widget>[
            const SizedBox(height: Gap.md),
            SecondaryButton(
              label: actionLabel!,
              onTap: onAction,
              expand: false,
            ),
          ],
        ],
      ),
    );
  }
}
