/// 学委 · 通知
///
/// 通知 → 解析五节 → 逐条核对 → 确认写入时间轴。
/// 克制点：不自动改日程，必须人工确认一次；原文没写就标「未提及」。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:file_picker/file_picker.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../domain/models.dart';

/// 通知屏
class NoticePage extends ConsumerWidget {
  const NoticePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final notices = ref.watch(noticesProvider);

    return PageScaffold(
      title: '通知',
      kicker: _kicker(notices.value),
      trailing: CircleIconButton(
        icon: AppIcons.plus,
        border: XueweiColors.of(context).hairlineStrong,
        semanticLabel: '粘贴新通知',
        onTap: () => _showPasteSheet(context),
      ),
      onRefresh: () async {
        ref.invalidate(noticesProvider);
        await ref.read(noticesProvider.future);
      },
      body: AsyncView<List<Notice>>(
        value: notices,
        onRetry: () => ref.invalidate(noticesProvider),
        loading: const Padding(
          padding: EdgeInsets.symmetric(horizontal: Gap.page),
          child: Skeleton(
            child: Column(
              children: <Widget>[
                SkeletonBox(height: 120, radius: Radii.cardBr),
                SizedBox(height: Gap.md),
                SkeletonBox(height: 120, radius: Radii.cardBr),
              ],
            ),
          ),
        ),
        builder: (list) {
          if (list.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: EmptyState(
                icon: AppIcons.notice,
                title: '暂无通知',
                description: '粘贴班群通知，自动整理待办和截止时间。',
                actionLabel: '粘贴通知',
                onAction: () => _showPasteSheet(context),
              ),
            );
          }

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < list.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gap.md),
                    child: FadeUpIn(
                      index: i,
                      child: Dismissible(
                        key: ValueKey<String>('notice-swipe-${list[i].id}'),
                        direction: DismissDirection.horizontal,
                        confirmDismiss: (_) async {
                          // 左右滑都只是打开详情，不删除通知；返回 false 让卡片归位。
                          context.push('/notice/${list[i].id}');
                          return false;
                        },
                        background: _SwipeOpenBackground(
                          alignment: Alignment.centerLeft,
                          color: c.blueWash,
                        ),
                        secondaryBackground: _SwipeOpenBackground(
                          alignment: Alignment.centerRight,
                          color: c.blueWash,
                        ),
                        child: _NoticeCard(notice: list[i]),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _kicker(List<Notice>? list) {
    if (list == null) return '加载中…';
    final pending = list.where((n) => !n.isConfirmed).length;
    if (pending == 0) return '全部已确认';
    return '$pending 条待确认';
  }

  void _showPasteSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => const _PasteNoticeSheet(),
    );
  }
}

/// 通知卡
class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.notice});

  final Notice notice;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final pending = !notice.isConfirmed;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.md),
      onTap: () => context.push('/notice/${notice.id}'),
      borderColor: pending ? c.amber.withValues(alpha: 0.55) : c.hairline,
      borderWidth: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              LineIcon(AppIcons.notice, size: IconSize.sm, color: c.pencil),
              const SizedBox(width: Gap.xs),
              Expanded(
                child: Text(
                  notice.source,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ),
              if (pending)
                const AppTag('待确认', tone: TagTone.amber)
              else
                const AppTag('已确认', tone: TagTone.green, icon: AppIcons.check),
            ],
          ),
          const SizedBox(height: Gap.sm),
          Text(
            notice.rawText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.bodySm.copyWith(color: c.inkSoft, height: 1.45),
          ),
          const SizedBox(height: Gap.sm),
          Row(
            children: <Widget>[
              Text(
                '识别 ${notice.fields.where((f) => !f.isMissing).length} 项',
                style: AppText.caption.copyWith(
                  color: c.blue,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '去确认',
                style: AppText.caption.copyWith(
                  color: c.blue,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 2),
              LineIcon(AppIcons.chevronRight, size: 14, color: c.blue),
            ],
          ),
        ],
      ),
    );
  }
}

/// 通知滑动时露出的提示底色；只表达“打开看看”，不做删除。
class _SwipeOpenBackground extends StatelessWidget {
  const _SwipeOpenBackground({required this.alignment, required this.color});

  final Alignment alignment;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: Gap.xl),
      decoration: BoxDecoration(color: color, borderRadius: Radii.cardBr),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          LineIcon(AppIcons.quote, color: c.blue, size: IconSize.md),
          const SizedBox(width: Gap.sm),
          Text('查看', style: AppText.label.copyWith(color: c.blue)),
        ],
      ),
    );
  }
}

/// 粘贴新通知弹层
class _PasteNoticeSheet extends ConsumerStatefulWidget {
  const _PasteNoticeSheet();

  @override
  ConsumerState<_PasteNoticeSheet> createState() => _PasteNoticeSheetState();
}

class _PasteNoticeSheetState extends ConsumerState<_PasteNoticeSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _parsing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 解析原文并进入五节核对页；失败时保留弹层和已输入内容
  Future<void> _parse() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先粘贴通知内容')));
      return;
    }
    setState(() => _parsing = true);
    try {
      final notice = await ref
          .read(noticeRepositoryProvider)
          .parseRawText(text);
      ref
        ..invalidate(noticesProvider)
        ..invalidate(pendingNoticesProvider)
        ..invalidate(pendingNoticeCountProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      context.push('/notice/${notice.id}');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('识别失败：$error')));
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }

  /// 选择通知截图，OCR 成功后回填原文，由用户校对再解析。
  Future<void> _recognizeScreenshot() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: false,
    );
    final path = result?.files.single.path;
    if (path == null || !mounted) return;
    setState(() => _parsing = true);
    try {
      final text = await ref
          .read(noticeRepositoryProvider)
          .recognizeImage(path);
      if (!mounted) return;
      if (text.trim().isEmpty) {
        throw StateError('未识别到文字，请换张清晰的图片或直接粘贴');
      }
      _controller.text = text.trim();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('文字已识别，请核对后继续')));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('截图识别失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          Gap.xl,
          Gap.md,
          Gap.xl,
          Gap.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('粘贴通知', style: AppText.headline.copyWith(color: c.ink)),
            const SizedBox(height: Gap.xs),
            Text(
              '自动提取待办、时间和要带的物品，确认后加入待办。',
              style: AppText.caption.copyWith(color: c.pencil),
            ),
            const SizedBox(height: Gap.xs),
            Text(
              '上传通知截图前，请确认你有权使用且已获得必要授权。',
              style: AppText.caption.copyWith(color: c.pencilFaint),
            ),
            const SizedBox(height: Gap.lg),
            TextField(
              controller: _controller,
              maxLines: 6,
              minLines: 4,
              autofocus: true,
              style: AppText.body.copyWith(color: c.ink),
              decoration: const InputDecoration(hintText: '粘贴班群通知…'),
            ),
            const SizedBox(height: Gap.lg),
            Row(
              children: <Widget>[
                Expanded(
                  child: SecondaryButton(
                    label: _parsing ? '识别中…' : '截图识别',
                    icon: AppIcons.image,
                    onTap: _parsing ? null : _recognizeScreenshot,
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: PrimaryButton(
                    label: _parsing ? '识别中…' : '开始识别',
                    icon: AppIcons.sparkle,
                    loading: _parsing,
                    onTap: _parsing ? null : _parse,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
