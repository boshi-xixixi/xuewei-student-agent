/// 可控学习偏好记忆：查看、编辑、删除、关闭和清空账号中的明确偏好。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/remote/api_client.dart';
import '../../domain/auth.dart';

/// 学习记忆管理页；账号同步，不保存聊天正文或自动推断。
class LearningMemoryPage extends ConsumerStatefulWidget {
  const LearningMemoryPage({super.key});

  @override
  ConsumerState<LearningMemoryPage> createState() =>
      _LearningMemoryPageState();
}

class _LearningMemoryPageState extends ConsumerState<LearningMemoryPage> {
  /// 服务端已保存的版本，用于判断是否存在未保存修改。
  LearningMemory _saved = LearningMemory.empty;

  /// 页面当前编辑草稿；点击保存后才写入账号。
  LearningMemory _draft = LearningMemory.empty;

  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  /// 读取账号记忆；失败时保留可重试错误页，不假装已经清空。
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final memory = await ref
          .read(authRepositoryProvider)
          .getLearningMemory();
      if (!mounted) return;
      setState(() {
        _saved = memory;
        _draft = memory;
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

  /// 当前草稿是否与服务端版本不同。
  bool get _dirty =>
      _draft.enabled != _saved.enabled ||
      _draft.items.length != _saved.items.length ||
      !_sameItems(_draft.items, _saved.items);

  /// 比较两个有序列表，避免仅因开关相同就重复保存。
  bool _sameItems(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index += 1) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }

  /// 保存整份草稿；服务端会再次校验并规范化空白和重复项。
  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final saved = await ref
          .read(authRepositoryProvider)
          .saveLearningMemory(_draft);
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _draft = saved;
      });
      _showMessage('已保存，后续问答会按开关使用这些偏好');
    } on Object catch (error) {
      if (mounted) _showMessage(apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 显示轻量操作反馈，不使用成功提示掩盖保存失败。
  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 添加或编辑一条偏好；返回文本为空时不修改列表。
  Future<void> _editItem({int? index}) async {
    final initial = index == null ? '' : _draft.items[index];
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _MemoryEditDialog(initial: initial),
    );
    if (result == null || result.isEmpty || !mounted) return;
    if (result.length > 120) {
      _showMessage('每条偏好最多 120 字');
      return;
    }
    final items = [..._draft.items];
    if (index == null) {
      if (items.length >= 20) {
        _showMessage('最多保存 20 条，请先删除不需要的偏好');
        return;
      }
      items.add(result);
    } else {
      items[index] = result;
    }
    setState(() => _draft = _draft.copyWith(items: items));
  }

  /// 删除单条偏好前不弹二次确认，因为仍需点击保存才会同步。
  void _removeItem(int index) {
    final items = [..._draft.items]..removeAt(index);
    setState(() => _draft = _draft.copyWith(items: items));
  }

  /// 清空全部条目并关闭记忆；需用户明确确认，保存后才删除服务端内容。
  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空全部学习偏好？'),
        content: const Text('清空并保存后，助手不再读取这些内容。此操作不会删除聊天记录。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _draft = const LearningMemory(enabled: false, items: <String>[]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return DetailScaffold(
      title: '学习偏好记忆',
      subtitle: '只记住你主动写下的学习习惯，随时可修改、关闭或清空',
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: _buildBody(c),
      ),
      footer: _loading || _error != null
          ? null
          : PrimaryButton(
              label: _dirty ? '保存修改' : '已保存',
              icon: AppIcons.check,
              loading: _saving,
              onTap: _dirty && !_saving ? _save : null,
            ),
    );
  }

  /// 根据加载、错误和正常状态构建页面主体。
  Widget _buildBody(XueweiColors c) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.only(top: Gap.xxxl),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final error = _error;
    if (error != null) {
      return AppCard(
        child: Column(
          children: <Widget>[
            Text('暂时无法读取学习记忆', style: AppText.bodyStrong),
            const SizedBox(height: Gap.sm),
            Text(
              error,
              style: AppText.caption.copyWith(color: c.pencil),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Gap.md),
            SecondaryButton(label: '重新加载', onTap: _load),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('在问答中使用学习偏好', style: AppText.bodyStrong),
                    const SizedBox(height: Gap.xs),
                    Text(
                      _draft.enabled
                          ? '开启后，助手会参考这些偏好调整解释和安排；真实课程、待办和通知仍以原始记录为准。'
                          : '关闭后不会发送给模型，已保存的条目仍保留在账号中。',
                      style: AppText.caption.copyWith(
                        color: c.pencil,
                        height: 1.55,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: _draft.enabled,
                onChanged: (value) => setState(
                  () => _draft = _draft.copyWith(enabled: value),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.lg),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '我的偏好（${_draft.items.length}/20）',
                style: AppText.bodyStrong,
              ),
            ),
            GhostButton(
              label: '添加',
              icon: AppIcons.plus,
              onTap: _draft.items.length >= 20 ? null : () => _editItem(),
            ),
          ],
        ),
        const SizedBox(height: Gap.sm),
        if (_draft.items.isEmpty)
          AppCard(
            child: Column(
              children: <Widget>[
                LineIcon(AppIcons.sparkle, size: 26, color: c.blue),
                const SizedBox(height: Gap.md),
                Text('还没有保存学习偏好', style: AppText.bodyStrong),
                const SizedBox(height: Gap.xs),
                Text(
                  '可以写你偏好的讲解方式、专注时长或复习节奏。',
                  style: AppText.caption.copyWith(color: c.pencil),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else
          AppCard(
            padding: const EdgeInsets.symmetric(
              horizontal: Gap.lg,
              vertical: Gap.xs,
            ),
            child: Column(
              children: <Widget>[
                for (var index = 0; index < _draft.items.length; index += 1) ...[
                  if (index > 0) Divider(color: c.hairline, height: 1),
                  _MemoryTile(
                    text: _draft.items[index],
                    onEdit: () => _editItem(index: index),
                    onDelete: () => _removeItem(index),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: Gap.lg),
        AppCard(
          color: c.blueWash.withValues(alpha: 0.45),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('使用边界', style: AppText.bodyStrong),
              const SizedBox(height: Gap.sm),
              Text(
                '只保存你在本页主动添加并确认的内容，不会自动从聊天中提取。'
                '请勿写入密码、身份证号、详细住址或其他敏感信息。\n\n'
                '偏好不是事实记录，不能替代课表、截止时间、通知原文和课件来源；'
                '关闭或清空并保存后，后续新问答立即不再读取。',
                style: AppText.caption.copyWith(
                  color: c.inkSoft,
                  height: 1.65,
                ),
              ),
              if (_draft.items.isNotEmpty) ...<Widget>[
                const SizedBox(height: Gap.sm),
                GhostButton(
                  label: '清空全部偏好',
                  icon: AppIcons.trash,
                  color: c.red,
                  onTap: _clearAll,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 添加或编辑偏好的对话框；控制器由对话框 State 自己释放。
class _MemoryEditDialog extends StatefulWidget {
  const _MemoryEditDialog({required this.initial});

  final String initial;

  @override
  State<_MemoryEditDialog> createState() => _MemoryEditDialogState();
}

class _MemoryEditDialogState extends State<_MemoryEditDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 关闭对话框并返回去除首尾空白的文本。
  void _submit() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial.isEmpty ? '添加学习偏好' : '编辑学习偏好'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 120,
        maxLines: 3,
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(
          hintText: '例如：讲错题时先给一步提示，再给完整答案',
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}

/// 单条记忆及编辑、删除操作。
class _MemoryTile extends StatelessWidget {
  const _MemoryTile({
    required this.text,
    required this.onEdit,
    required this.onDelete,
  });

  final String text;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(color: c.blue, shape: BoxShape.circle),
          ),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Text(
              text,
              style: AppText.bodySm.copyWith(height: 1.55),
            ),
          ),
          IconButton(
            tooltip: '编辑这条偏好',
            onPressed: onEdit,
            visualDensity: VisualDensity.compact,
            icon: LineIcon(AppIcons.edit, size: 17, color: c.pencil),
          ),
          IconButton(
            tooltip: '删除这条偏好',
            onPressed: onDelete,
            visualDensity: VisualDensity.compact,
            icon: LineIcon(AppIcons.trash, size: 17, color: c.red),
          ),
        ],
      ),
    );
  }
}
