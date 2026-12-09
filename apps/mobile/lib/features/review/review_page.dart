/// 今日复习队列、翻卡评分与手动建卡。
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
import '../../domain/models.dart';
import '../../domain/study_records.dart';

/// 今日复习页；[courseId] 非空时只展示该课程的到期卡片。
class ReviewPage extends ConsumerStatefulWidget {
  const ReviewPage({super.key, this.courseId});

  final String? courseId;

  @override
  ConsumerState<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends ConsumerState<ReviewPage> {
  final List<ReviewCard> _queue = <ReviewCard>[];
  bool _loaded = false;
  bool _revealed = false;
  bool _submitting = false;
  Object? _error;
  String? _retryReviewId;
  int? _retryRating;
  int _completed = 0;
  DateTime? _cardStartedAt;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  /// 加载到期卡片；重试时保留已经完成的本轮进度。
  Future<void> _load() async {
    setState(() {
      _error = null;
      _loaded = false;
    });
    try {
      final queue = await ref
          .read(studyRecordRepositoryProvider)
          .reviewQueue(courseId: widget.courseId);
      if (!mounted) return;
      setState(() {
        _queue
          ..clear()
          ..addAll(queue.items);
        _loaded = true;
        _prepareCard();
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _error = error;
          _loaded = true;
        });
      }
    }
  }

  /// 重置当前卡的翻页与计时状态。
  void _prepareCard() {
    _revealed = false;
    _retryReviewId = null;
    _retryRating = null;
    _cardStartedAt = DateTime.now();
  }

  /// 生成同一卡片同一评分动作的稳定幂等 ID。
  String _newReviewId(ReviewCard card) =>
      'review-${card.id}-${DateTime.now().microsecondsSinceEpoch}';

  /// 提交评分；失败后保留原 ID 和评分，只允许重试同一请求。
  Future<void> _rate(int rating) async {
    if (_submitting || _queue.isEmpty) return;
    if (!_revealed && _retryReviewId == null) return;
    // 同一幂等请求必须保持原评分；否则首次已成功时会造成界面与真实记录不一致。
    if (_retryReviewId != null &&
        _retryRating != null &&
        _retryRating != rating) {
      return;
    }
    final card = _queue.first;
    final reviewId = _retryReviewId ?? _newReviewId(card);
    setState(() {
      _submitting = true;
      _error = null;
      _retryReviewId = reviewId;
      _retryRating = rating;
    });
    try {
      final spent = _cardStartedAt == null
          ? null
          : DateTime.now()
                .difference(_cardStartedAt!)
                .inSeconds
                .clamp(0, 86400);
      await ref
          .read(studyRecordRepositoryProvider)
          .submitReview(
            card.id,
            rating: rating,
            clientReviewId: reviewId,
            timeSpentSec: spent,
          );
      if (!mounted) return;
      setState(() {
        _queue.removeAt(0);
        _completed++;
        _retryReviewId = null;
        _retryRating = null;
        _prepareCard();
      });
      ref.invalidate(reviewQueueProvider(widget.courseId));
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 打开手动建卡弹层，成功后加入当前队列。
  Future<void> _createCard() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReviewCardEditor(courseId: widget.courseId),
    );
    if (created == true) {
      ref.invalidate(reviewQueueProvider(widget.courseId));
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final total = _queue.length + _completed;
    return DetailScaffold(
      title: widget.courseId == null ? '今日复习' : '课程复习',
      subtitle: '先回想答案，再翻开对照；评分只用于安排下次复习',
      actions: <Widget>[
        IconButton(
          tooltip: '新建复习卡',
          onPressed: _createCard,
          icon: const LineIcon(AppIcons.plus),
        ),
      ],
      onRefresh: _load,
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (total > 0) ...<Widget>[
              Text(
                '本轮已完成 $_completed / $total',
                style: AppText.caption.copyWith(color: c.pencil),
              ),
              const SizedBox(height: Gap.sm),
              LinearProgressIndicator(
                value: _completed / total,
                minHeight: 4,
                color: c.blue,
                backgroundColor: c.paperSunken,
              ),
              const SizedBox(height: Gap.xl),
            ],
            if (!_loaded)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: Gap.xxxl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null && _queue.isEmpty)
              EmptyState(
                icon: AppIcons.circleAlert,
                title: '复习队列加载失败',
                description: apiErrorMessage(_error!),
                actionLabel: '重试',
                onAction: _load,
              )
            else if (_queue.isEmpty)
              EmptyState(
                icon: AppIcons.book,
                title: _completed > 0 ? '本轮复习完成' : '今天没有到期卡片',
                description: _completed > 0
                    ? '已提交 $_completed 张卡片，下次复习时间由真实评分结果安排。'
                    : '可以手动创建问答卡，后续会按遗忘情况安排复习。',
                actionLabel: '新建复习卡',
                onAction: _createCard,
              )
            else ...<Widget>[
              _ReviewCardFace(
                card: _queue.first,
                revealed: _revealed || _retryReviewId != null,
                onReveal: () => setState(() => _revealed = true),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: Gap.md),
                Container(
                  padding: const EdgeInsets.all(Gap.md),
                  decoration: BoxDecoration(
                    color: c.redWash,
                    borderRadius: Radii.controlBr,
                  ),
                  child: Text(
                    '评分提交失败：${apiErrorMessage(_error!)}。请重试刚才的评分，不要改选其他分数，以免重复提交。',
                    style: AppText.caption.copyWith(color: c.red, height: 1.5),
                  ),
                ),
              ],
              const SizedBox(height: Gap.xl),
              if (!_revealed && _retryReviewId == null)
                PrimaryButton(
                  label: '显示答案',
                  icon: AppIcons.book,
                  onTap: () => setState(() => _revealed = true),
                )
              else ...<Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: SecondaryButton(
                        label: '忘记',
                        loading: _submitting && _retryRating == 1,
                        onTap: _submitting ? null : () => _rate(1),
                      ),
                    ),
                    const SizedBox(width: Gap.sm),
                    Expanded(
                      child: SecondaryButton(
                        label: '模糊',
                        loading: _submitting && _retryRating == 2,
                        onTap: _submitting ? null : () => _rate(2),
                      ),
                    ),
                    const SizedBox(width: Gap.sm),
                    Expanded(
                      child: PrimaryButton(
                        label: '记住',
                        loading: _submitting && _retryRating == 3,
                        onTap: _submitting ? null : () => _rate(3),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.sm),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: GhostButton(
                        label: '熟悉（4）',
                        onTap: _submitting ? null : () => _rate(4),
                      ),
                    ),
                    Expanded(
                      child: GhostButton(
                        label: '熟练（5）',
                        onTap: _submitting ? null : () => _rate(5),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: Gap.md),
              Text(
                '忘记/模糊会安排较早复习；记住及以上会延长间隔。评分结果以服务端返回为准。',
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: c.pencil),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 问答卡正反面；未翻开时只显示问题和来源标签。
class _ReviewCardFace extends StatelessWidget {
  const _ReviewCardFace({
    required this.card,
    required this.revealed,
    required this.onReveal,
  });

  final ReviewCard card;
  final bool revealed;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final points = card.knowledgePoints.isNotEmpty
        ? card.knowledgePoints
        : card.tags;
    return AppCard(
      padding: const EdgeInsets.all(Gap.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AppTag(
                revealed ? '答案' : '问题',
                tone: revealed ? TagTone.blue : TagTone.amber,
              ),
              const Spacer(),
              if (card.pageStart != null)
                Text(
                  card.pageStart == card.pageEnd || card.pageEnd == null
                      ? '第 ${card.pageStart} 页'
                      : '第 ${card.pageStart}-${card.pageEnd} 页',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
            ],
          ),
          const SizedBox(height: Gap.xl),
          Text(
            revealed ? card.answer : card.question,
            style: AppText.title.copyWith(height: 1.55, color: c.ink),
          ),
          if (!revealed) ...<Widget>[
            const SizedBox(height: Gap.lg),
            Center(
              child: TextButton(
                onPressed: onReveal,
                child: const Text('先在心里回想，再点此翻看答案'),
              ),
            ),
          ] else if (card.evidence?.isNotEmpty == true) ...<Widget>[
            const SizedBox(height: Gap.xl),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Gap.md),
              decoration: BoxDecoration(
                color: c.paperSunken.withValues(alpha: 0.6),
                borderRadius: Radii.controlBr,
              ),
              child: Text(
                '原文依据\n${card.evidence}',
                maxLines: 8,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(color: c.pencil, height: 1.55),
              ),
            ),
          ],
          if (points.isNotEmpty) ...<Widget>[
            const SizedBox(height: Gap.lg),
            Wrap(
              spacing: Gap.xs,
              runSpacing: Gap.xs,
              children: <Widget>[
                for (final point in points.take(4))
                  AppTag(point, tone: TagTone.neutral),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 手动创建复习卡；课程和知识点均为可选项。
class _ReviewCardEditor extends ConsumerStatefulWidget {
  const _ReviewCardEditor({this.courseId});

  final String? courseId;

  @override
  ConsumerState<_ReviewCardEditor> createState() => _ReviewCardEditorState();
}

class _ReviewCardEditorState extends ConsumerState<_ReviewCardEditor> {
  final TextEditingController _question = TextEditingController();
  final TextEditingController _answer = TextEditingController();
  final TextEditingController _points = TextEditingController();
  String? _courseId;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _courseId = widget.courseId;
  }

  @override
  void dispose() {
    _question.dispose();
    _answer.dispose();
    _points.dispose();
    super.dispose();
  }

  /// 校验并创建卡片；标签按逗号、中文逗号或换行拆分去重。
  Future<void> _save() async {
    final question = _question.text.trim();
    final answer = _answer.text.trim();
    if (question.isEmpty || answer.isEmpty) {
      setState(() => _error = '请填写问题和答案');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final points = _points.text
          .split(RegExp(r'[,，\n]'))
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toSet()
          .take(20)
          .toList();
      await ref
          .read(studyRecordRepositoryProvider)
          .createReviewCard(
            question: question,
            answer: answer,
            courseId: _courseId,
            knowledgePoints: points,
          );
      if (mounted) Navigator.pop(context, true);
    } on Object catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final courses = ref.watch(coursesProvider).value ?? const <Course>[];
    final selectedExists = courses.any((course) => course.id == _courseId);
    return Padding(
      padding: EdgeInsets.only(
        left: Gap.page,
        right: Gap.page,
        top: Gap.xl,
        bottom: MediaQuery.viewInsetsOf(context).bottom + Gap.xl,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('新建复习卡', style: AppText.headline),
            const SizedBox(height: Gap.lg),
            DropdownButtonFormField<String>(
              initialValue: selectedExists ? _courseId : null,
              decoration: const InputDecoration(labelText: '关联课程（选填）'),
              items: <DropdownMenuItem<String>>[
                const DropdownMenuItem(value: null, child: Text('不关联课程')),
                for (final course in courses)
                  DropdownMenuItem(value: course.id, child: Text(course.name)),
              ],
              onChanged: widget.courseId == null
                  ? (value) => setState(() => _courseId = value)
                  : null,
            ),
            const SizedBox(height: Gap.md),
            TextField(
              controller: _question,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: '问题',
                hintText: '例如：牛顿第二定律的表达式和适用条件？',
              ),
            ),
            const SizedBox(height: Gap.md),
            TextField(
              controller: _answer,
              maxLines: 5,
              decoration: const InputDecoration(labelText: '答案'),
            ),
            const SizedBox(height: Gap.md),
            TextField(
              controller: _points,
              decoration: const InputDecoration(
                labelText: '知识点（选填）',
                hintText: '多个知识点用逗号分隔',
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: Gap.md),
              Text(
                _error!,
                style: AppText.caption.copyWith(
                  color: XueweiColors.of(context).red,
                ),
              ),
            ],
            const SizedBox(height: Gap.xl),
            PrimaryButton(
              label: '保存并加入复习',
              icon: AppIcons.check,
              loading: _saving,
              onTap: _save,
            ),
          ],
        ),
      ),
    );
  }
}
