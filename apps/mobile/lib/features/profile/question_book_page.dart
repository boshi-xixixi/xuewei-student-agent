/// 错题/好题收藏与图片 OCR 入口。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../data/remote/question_book_repository.dart';
import '../../domain/question_book.dart';

/// 题目收藏列表，支持错题/好题切换。
class QuestionBookPage extends ConsumerStatefulWidget {
  const QuestionBookPage({super.key});

  @override
  ConsumerState<QuestionBookPage> createState() => _QuestionBookPageState();
}

class _QuestionBookPageState extends ConsumerState<QuestionBookPage> {
  String _type = 'wrong';
  List<QuestionItem> _items = <QuestionItem>[];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  /// 读取当前类型题目；失败不保留旧数据冒充最新结果。
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ref
          .read(questionBookRepositoryProvider)
          .list(type: _type);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(error);
        _loading = false;
      });
    }
  }

  /// 切换错题/好题并重新请求。
  Future<void> _switchType(String type) async {
    if (type == _type) return;
    setState(() => _type = type);
    await _load();
  }

  /// 打开识别页；返回 true 时刷新列表。
  Future<void> _openCapture() async {
    final saved = await context.push<bool>(
      '/questions/capture?type=$_type',
    );
    if (saved == true && mounted) await _load();
  }

  /// 打开手动新建/编辑页面。
  Future<void> _openEditor({QuestionItem? question}) async {
    final saved = await context.push<bool>(
      '/questions/edit',
      extra: question,
    );
    if (saved == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return DetailScaffold(
      title: '错题与好题',
      subtitle: '图片识别只生成题干候选，核对后再保存',
      actions: <Widget>[
        IconButton(
          tooltip: '手动添加',
          onPressed: () => _openEditor(),
          icon: LineIcon(AppIcons.plus, color: c.ink),
        ),
      ],
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: _TypeChip(
                    label: '错题',
                    selected: _type == 'wrong',
                    onTap: () => _switchType('wrong'),
                  ),
                ),
                const SizedBox(width: Gap.sm),
                Expanded(
                  child: _TypeChip(
                    label: '好题',
                    selected: _type == 'good',
                    onTap: () => _switchType('good'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.lg),
            PrimaryButton(
              label: '选择题目图片并识别',
              icon: AppIcons.scan,
              onTap: _openCapture,
            ),
            const SizedBox(height: Gap.lg),
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: Gap.xxxl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              AppCard(
                child: Column(
                  children: <Widget>[
                    Text('题目暂时无法加载', style: AppText.bodyStrong),
                    const SizedBox(height: Gap.sm),
                    Text(
                      _error!,
                      style: AppText.caption.copyWith(color: c.pencil),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Gap.md),
                    SecondaryButton(label: '重新加载', onTap: _load),
                  ],
                ),
              )
            else if (_items.isEmpty)
              AppCard(
                child: Column(
                  children: <Widget>[
                    LineIcon(AppIcons.book, size: 28, color: c.blue),
                    const SizedBox(height: Gap.md),
                    Text('还没有收藏题目', style: AppText.bodyStrong),
                    const SizedBox(height: Gap.xs),
                    Text(
                      '可选择相册或文件中的题目图片，也可以手动输入。',
                      style: AppText.caption.copyWith(color: c.pencil),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else
              for (final question in _items)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gap.sm),
                  child: AppCard(
                    onTap: () => _openEditor(question: question),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            AppTag(
                              question.isWrong ? '错题' : '好题',
                              tone: question.isWrong ? TagTone.red : TagTone.green,
                            ),
                            const Spacer(),
                            if (question.mediaCount > 0)
                              LineIcon(AppIcons.image, size: 16, color: c.pencil),
                          ],
                        ),
                        const SizedBox(height: Gap.sm),
                        Text(
                          question.displayTitle,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodySm.copyWith(height: 1.55),
                        ),
                        if ((question.answer ?? '').trim().isNotEmpty) ...<Widget>[
                          const SizedBox(height: Gap.xs),
                          Text(
                            '答案：${question.answer}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(color: c.pencil),
                          ),
                        ],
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

/// 错题/好题切换按钮。
class _TypeChip extends StatelessWidget {
  const _TypeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      onTap: onTap,
      elevated: false,
      borderColor: selected ? c.blue : c.hairline,
      color: selected ? c.blueWash.withValues(alpha: 0.55) : c.paperElevated,
      padding: const EdgeInsets.symmetric(vertical: Gap.md),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: AppText.bodySm.copyWith(
          color: selected ? c.blue : c.pencil,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }
}
