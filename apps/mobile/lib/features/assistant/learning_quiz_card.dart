/// 单张课件自测题卡。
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
import '../../domain/assistant.dart';
import '../../domain/learning_skill.dart';

/// 题干始终可见，答案默认隐藏；每张卡独立保存复习卡状态。
class LearningQuizCard extends ConsumerStatefulWidget {
  const LearningQuizCard({
    super.key,
    required this.question,
    required this.courseId,
    this.source,
    this.index = 0,
  });

  final LearningQuizQuestion question;
  final String courseId;

  /// 与 [LearningQuizQuestion.sourceRef] 对应的已校验课件来源。
  final AssistantSource? source;

  /// 仅用于题卡序号和无障碍标签。
  final int index;

  @override
  ConsumerState<LearningQuizCard> createState() => _LearningQuizCardState();
}

class _LearningQuizCardState extends ConsumerState<LearningQuizCard> {
  bool _revealed = false;
  bool _saving = false;
  bool _saved = false;
  String? _saveError;

  /// 切换答案可见性；收起不会清除已保存状态。
  void _toggleAnswer() {
    setState(() => _revealed = !_revealed);
  }

  /// 保存当前题；保存中与成功后都直接拦截，防止重复请求和重复卡片。
  Future<void> _save() async {
    if (_saving || _saved) return;
    final chunkId = widget.question.chunkId;
    if (chunkId == null) {
      setState(() => _saveError = '这道题缺少有效课件来源，暂时不能保存。');
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final draft = ReviewCardDraft.fromQuiz(
        courseId: widget.courseId,
        question: widget.question,
        source: widget.source,
      );
      await ref.read(learningSkillRepositoryProvider).saveReviewCard(draft);
      if (!mounted) return;
      setState(() => _saved = true);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _saveError = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 拼接真实页码；后端未返回页码时不编造“第 1 页”。
  String? _pageLabel() {
    final source = widget.source;
    final start = source?.pageStart;
    if (start == null) return null;
    final end = source?.pageEnd;
    if (end == null || end == start) return '第 $start 页';
    return '第 $start–$end 页';
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final question = widget.question;
    final knowledgePoint = question.knowledgePoint?.trim() ?? '';
    final explanation = question.explanation?.trim() ?? '';
    final pageLabel = _pageLabel();
    final materialName = widget.source?.materialName?.trim().isNotEmpty == true
        ? widget.source!.materialName!.trim()
        : widget.source?.title.trim();

    return AppCard(
      margin: const EdgeInsets.only(bottom: Gap.md),
      padding: const EdgeInsets.all(Gap.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AppTag('第 ${widget.index + 1} 题', tone: TagTone.blue),
              if (knowledgePoint.isNotEmpty) ...<Widget>[
                const SizedBox(width: Gap.sm),
                Flexible(
                  child: Text(
                    knowledgePoint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: c.pencil),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: Gap.md),
          Text(
            question.prompt,
            style: AppText.body.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w600,
              height: 1.65,
            ),
          ),
          const SizedBox(height: Gap.md),
          Pressable(
            onTap: _toggleAnswer,
            borderRadius: Radii.controlBr,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.xs),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  LineIcon(
                    _revealed ? AppIcons.eyeOff : AppIcons.eye,
                    size: IconSize.sm,
                    color: c.blue,
                  ),
                  const SizedBox(width: Gap.xs),
                  Text(
                    _revealed ? '收起答案' : '查看答案',
                    style: AppText.bodySm.copyWith(
                      color: c.blue,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_revealed) ...<Widget>[
            const SizedBox(height: Gap.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Gap.md),
              decoration: BoxDecoration(
                color: c.paperSunken.withValues(alpha: 0.62),
                borderRadius: Radii.controlBr,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('参考答案', style: AppText.label.copyWith(color: c.pencil)),
                  const SizedBox(height: Gap.xs),
                  Text(
                    question.answer,
                    style: AppText.body.copyWith(color: c.inkSoft, height: 1.7),
                  ),
                  if (explanation.isNotEmpty) ...<Widget>[
                    const SizedBox(height: Gap.md),
                    Text('解析', style: AppText.label.copyWith(color: c.pencil)),
                    const SizedBox(height: Gap.xs),
                    Text(
                      explanation,
                      style: AppText.bodySm.copyWith(
                        color: c.inkSoft,
                        height: 1.65,
                      ),
                    ),
                  ],
                  if (materialName != null || pageLabel != null) ...<Widget>[
                    const SizedBox(height: Gap.md),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: LineIcon(
                            AppIcons.book,
                            size: 14,
                            color: c.pencil,
                          ),
                        ),
                        const SizedBox(width: Gap.xs),
                        Expanded(
                          child: Text(
                            <String>[?materialName, ?pageLabel].join(' · '),
                            style: AppText.caption.copyWith(color: c.pencil),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: Gap.md),
            SecondaryButton(
              key: ValueKey<String>('save-review-${question.id}'),
              label: _saved
                  ? '已加入复习卡'
                  : _saving
                  ? '正在保存…'
                  : '加入复习卡',
              icon: _saved ? AppIcons.check : AppIcons.plus,
              loading: _saving,
              onTap: _saved || _saving ? null : _save,
            ),
            if (_saved)
              Padding(
                padding: const EdgeInsets.only(top: Gap.xs),
                child: Text(
                  '已保存到本课复习卡片，可在复习页继续巩固。',
                  style: AppText.caption.copyWith(color: c.green),
                ),
              ),
            if (_saveError != null)
              Padding(
                padding: const EdgeInsets.only(top: Gap.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _saveError!,
                      style: AppText.caption.copyWith(color: c.red),
                    ),
                    const SizedBox(height: Gap.xs),
                    GhostButton(
                      label: '重试保存',
                      icon: AppIcons.refresh,
                      color: c.red,
                      onTap: _save,
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
