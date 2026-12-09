/// 纪要 AI 复习候选的勾选、逐张确认与失败续存。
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
import '../../data/remote/api_client.dart';
import '../../domain/study_records.dart';

/// 从指定纪要生成候选；[minuteId] 必须是纪要自身 ID，而非录音 ID。
class ReviewCandidatesSheet extends ConsumerStatefulWidget {
  const ReviewCandidatesSheet({
    super.key,
    required this.minuteId,
    required this.courseId,
  });

  final String minuteId;
  final String courseId;

  @override
  ConsumerState<ReviewCandidatesSheet> createState() =>
      _ReviewCandidatesSheetState();
}

class _ReviewCandidatesSheetState extends ConsumerState<ReviewCandidatesSheet> {
  List<ReviewCandidate> _candidates = const <ReviewCandidate>[];
  final Set<int> _selected = <int>{};
  final Set<int> _saved = <int>{};
  bool _loading = true;
  bool _saving = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_generate);
  }

  /// 请求 AI 候选；返回后默认全选，由用户决定是否保存。
  Future<void> _generate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(studyRecordRepositoryProvider)
          .aiReviewCandidates(widget.minuteId);
      if (!mounted) return;
      setState(() {
        _candidates = result;
        _selected
          ..clear()
          ..addAll(Iterable<int>.generate(result.length));
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 逐张保存所选候选；已成功项立即标记，失败后重试只处理剩余项。
  Future<void> _saveSelected() async {
    if (_saving || _selected.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      for (var i = 0; i < _candidates.length; i++) {
        if (!_selected.contains(i) || _saved.contains(i)) continue;
        await ref
            .read(studyRecordRepositoryProvider)
            .createReviewFromCandidate(
              minuteId: widget.minuteId,
              courseId: widget.courseId,
              candidate: _candidates[i],
            );
        if (!mounted) return;
        setState(() {
          _saved.add(i);
          _selected.remove(i);
        });
      }
      if (!mounted) return;
      final savedCount = _saved.length;
      if (savedCount > 0) Navigator.pop(context, savedCount);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.82,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Gap.page,
            Gap.md,
            Gap.page,
            Gap.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'AI 复习卡候选',
                      style: AppText.headline.copyWith(color: c.ink),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const LineIcon(AppIcons.x),
                  ),
                ],
              ),
              Text(
                '候选只有确认后才会保存；每张卡保留纪要来源和原文依据。',
                style: AppText.caption.copyWith(color: c.pencil),
              ),
              const SizedBox(height: Gap.lg),
              Expanded(child: _buildContent(c)),
              if (_candidates.isNotEmpty && !_loading) ...<Widget>[
                const SizedBox(height: Gap.md),
                PrimaryButton(
                  label: _saved.isEmpty
                      ? '保存所选 ${_selected.length} 张'
                      : '继续保存剩余 ${_selected.length} 张（已保存 ${_saved.length} 张）',
                  icon: AppIcons.check,
                  loading: _saving,
                  onTap: _selected.isEmpty ? null : _saveSelected,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 构建加载、失败或候选列表。
  Widget _buildContent(XueweiColors c) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CircularProgressIndicator(),
            SizedBox(height: Gap.md),
            Text('正在依据纪要原文生成候选…'),
          ],
        ),
      );
    }
    if (_error != null && _candidates.isEmpty) {
      return EmptyState(
        icon: AppIcons.circleAlert,
        title: '暂时无法生成复习卡',
        description: apiErrorMessage(_error!),
        actionLabel: '重试',
        onAction: _generate,
      );
    }
    if (_candidates.isEmpty) {
      return const EmptyState(
        icon: AppIcons.book,
        title: '没有生成有效候选',
        description: '可以回到复习页手动建卡，或稍后重新生成。',
      );
    }
    return ListView(
      children: <Widget>[
        if (_error != null)
          Container(
            margin: const EdgeInsets.only(bottom: Gap.md),
            padding: const EdgeInsets.all(Gap.md),
            decoration: BoxDecoration(
              color: c.redWash,
              borderRadius: Radii.controlBr,
            ),
            child: Text(
              '保存中断：${apiErrorMessage(_error!)}。已成功的卡片不会重复提交，请重试剩余卡片。',
              style: AppText.caption.copyWith(color: c.red, height: 1.5),
            ),
          ),
        for (var i = 0; i < _candidates.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.sm),
            child: AppCard(
              padding: const EdgeInsets.fromLTRB(
                Gap.sm,
                Gap.md,
                Gap.md,
                Gap.md,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Checkbox(
                    value: _saved.contains(i) ? true : _selected.contains(i),
                    onChanged: _saved.contains(i) || _saving
                        ? null
                        : (value) {
                            setState(() {
                              if (value == true) {
                                _selected.add(i);
                              } else {
                                _selected.remove(i);
                              }
                            });
                          },
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          _candidates[i].question,
                          style: AppText.bodyStrong.copyWith(
                            decoration: _saved.contains(i)
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        const SizedBox(height: Gap.xs),
                        Text(
                          _candidates[i].answer,
                          style: AppText.bodySm.copyWith(height: 1.5),
                        ),
                        if (_candidates[i].evidence.isNotEmpty) ...<Widget>[
                          const SizedBox(height: Gap.xs),
                          Text(
                            '依据：${_candidates[i].evidence}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: c.pencil,
                              height: 1.45,
                            ),
                          ),
                        ],
                        if (_saved.contains(i)) ...<Widget>[
                          const SizedBox(height: Gap.xs),
                          Text(
                            '已保存',
                            style: AppText.caption.copyWith(color: c.green),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
