/// AssistantPage 内的课件学习技能面板。
///
/// 面板自己保存本轮结构化结果与费曼追问历史，不写入普通问答会话。
/// 离开页面后题卡不会恢复，界面会明确说明这一边界。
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
import '../../domain/learning_skill.dart';
import '../../domain/models.dart';
import 'learning_quiz_card.dart';

/// 学习技能面板；[initialCourseId] 来自课程详情或普通问答当前课程。
class LearningSkillsPanel extends ConsumerStatefulWidget {
  const LearningSkillsPanel({
    super.key,
    this.initialCourseId,
    this.onClose,
    this.onCourseChanged,
  });

  final String? initialCourseId;
  final VoidCallback? onClose;

  /// 课程变化时同步给普通问答，让后续“问学委”也保留课程上下文。
  final ValueChanged<String?>? onCourseChanged;

  @override
  ConsumerState<LearningSkillsPanel> createState() =>
      _LearningSkillsPanelState();
}

class _LearningSkillsPanelState extends ConsumerState<LearningSkillsPanel> {
  final TextEditingController _topic = TextEditingController();
  final TextEditingController _followUpTopic = TextEditingController();
  String _skillId = 'quiz';
  String? _courseId;
  LearningSkillAnswer? _answer;
  List<LearningHistoryTurn> _history = const <LearningHistoryTurn>[];
  bool _sending = false;
  String? _error;
  String? _lastQuestion;
  List<LearningHistoryTurn> _lastRequestHistory = const <LearningHistoryTurn>[];

  @override
  void initState() {
    super.initState();
    _courseId = widget.initialCourseId;
  }

  @override
  void didUpdateWidget(covariant LearningSkillsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 历史会话恢复会让父页面课程变化；面板内自己触发的相同值不会清空结果。
    final nextCourseId = widget.initialCourseId;
    if (nextCourseId != oldWidget.initialCourseId &&
        nextCourseId != _courseId) {
      _changeCourse(nextCourseId);
    }
  }

  @override
  void dispose() {
    _topic.dispose();
    _followUpTopic.dispose();
    super.dispose();
  }

  /// 当前技能定义；目录未返回或加载失败时使用内置文案。
  LearningSkill get _skill => LearningSkill.byId(_skillId);

  /// 切换技能并清空旧结构，避免把 quiz 题卡误显示到费曼流程中。
  void _selectSkill(String skillId) {
    if (_sending || skillId == _skillId) return;
    setState(() {
      _skillId = skillId;
      _answer = null;
      _history = const <LearningHistoryTurn>[];
      _error = null;
      _lastQuestion = null;
    });
  }

  /// 切换课程后旧课件结果不能继续保存到新课程，因此必须清空。
  void _changeCourse(String? courseId) {
    if (_courseId == courseId) return;
    setState(() {
      _courseId = courseId;
      _answer = null;
      _history = const <LearningHistoryTurn>[];
      _error = null;
      _lastQuestion = null;
    });
    widget.onCourseChanged?.call(courseId);
  }

  /// 发起新练习；费曼追问走 [_followUp]，不会把旧结果当成新一轮起点。
  Future<void> _generate() async {
    if (_sending) return;
    final entered = _topic.text.trim();
    if (_skillId == 'feynman' && entered.length < 2) {
      setState(() => _error = '先写下你想弄懂的具体概念，例如“偏导数”。');
      return;
    }
    final question = entered.isEmpty ? _skill.suggestedPrompt : entered;
    final courseId = _courseId;
    if (courseId == null || courseId.isEmpty) {
      setState(() => _error = '请先选择一门课程，练习只能使用这门课的已解析课件。');
      return;
    }
    await _request(question: question, history: const <LearningHistoryTurn>[]);
  }

  /// 提交用户对费曼概念的理解或追问，并携带本轮最近六条文本历史。
  Future<void> _followUp() async {
    final question = _followUpTopic.text.trim();
    if (question.length < 2 || _sending) return;
    await _request(question: question, history: _history);
  }

  /// 执行技能请求；成功后用新结构替换当前结果，失败保留输入和重试问题。
  Future<void> _request({
    required String question,
    required List<LearningHistoryTurn> history,
  }) async {
    final courseId = _courseId;
    if (courseId == null || courseId.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
      _lastQuestion = question;
      _lastRequestHistory = history;
    });
    try {
      final repository = ref.read(learningSkillRepositoryProvider);
      final answer = await repository.chat(
        skillId: _skillId,
        courseId: courseId,
        question: question,
        history: history,
        questionCount: _skillId == 'quiz' ? 3 : null,
      );
      if (!mounted) return;
      final nextHistory = <LearningHistoryTurn>[
        ...history,
        LearningHistoryTurn(role: 'user', content: question),
        LearningHistoryTurn(role: 'assistant', content: answer.answer),
      ];
      setState(() {
        _answer = answer;
        _history = nextHistory.length > 6
            ? nextHistory.sublist(nextHistory.length - 6)
            : nextHistory;
        _topic.clear();
        _followUpTopic.clear();
        _lastQuestion = null;
        _lastRequestHistory = const <LearningHistoryTurn>[];
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// 使用最近一次失败的问题和历史重试，不要求用户重新输入。
  Future<void> _retry() async {
    final question = _lastQuestion ?? _topic.text.trim();
    if (question.isEmpty) return;
    await _request(question: question, history: _lastRequestHistory);
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final coursesValue = ref.watch(coursesProvider);
    final courses = coursesValue.value ?? const <Course>[];
    final selectedExists = courses.any((course) => course.id == _courseId);
    final selectedCourseId = selectedExists ? _courseId : null;
    final skills =
        ref.watch(learningSkillsProvider).value ?? LearningSkill.builtIn;
    final currentSkill = skills.firstWhere(
      (skill) => skill.id == _skillId,
      orElse: () => _skill,
    );

    return AppCard(
      margin: const EdgeInsets.only(bottom: Gap.xl),
      padding: const EdgeInsets.all(Gap.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _buildHeader(c),
          const SizedBox(height: Gap.sm),
          Text(
            '仅使用当前课程已解析课件；首版检索全部可用资料，暂不支持手动勾选。'
            '练习结果只保留在本页，不会写入普通问答或在刷新后恢复。',
            style: AppText.caption.copyWith(color: c.pencil, height: 1.55),
          ),
          const SizedBox(height: Gap.md),
          _buildCourseSelector(coursesValue, courses, selectedCourseId),
          const SizedBox(height: Gap.md),
          Row(
            children: <Widget>[
              Expanded(
                child: _SkillChoice(
                  key: const ValueKey<String>('learning-skill-quiz'),
                  icon: AppIcons.listChecks,
                  label: '课件自测',
                  selected: _skillId == 'quiz',
                  onTap: () => _selectSkill('quiz'),
                ),
              ),
              const SizedBox(width: Gap.sm),
              Expanded(
                child: _SkillChoice(
                  key: const ValueKey<String>('learning-skill-feynman'),
                  icon: AppIcons.chat,
                  label: '费曼讲解',
                  selected: _skillId == 'feynman',
                  onTap: () => _selectSkill('feynman'),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.md),
          TextField(
            key: const ValueKey<String>('learning-topic'),
            controller: _topic,
            minLines: 2,
            maxLines: 4,
            enabled: !_sending,
            textInputAction: TextInputAction.done,
            style: AppText.body.copyWith(color: c.ink),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              hintText: currentSkill.inputPlaceholder,
              hintStyle: AppText.bodySm.copyWith(color: c.pencilFaint),
              filled: true,
              fillColor: c.paperSunken.withValues(alpha: 0.55),
              border: OutlineInputBorder(
                borderRadius: Radii.controlBr,
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.all(Gap.md),
            ),
          ),
          const SizedBox(height: Gap.sm),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _skillId == 'quiz' ? '每次 3 道，依据课件逐题校验' : '用自己的话回答检查问题，再继续追问',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ),
              const SizedBox(width: Gap.sm),
              Flexible(
                child: PrimaryButton(
                  key: const ValueKey<String>('learning-generate'),
                  label: _sending
                      ? '正在生成'
                      : _answer != null
                      ? '重新生成'
                      : _skillId == 'quiz'
                      ? '开始自测'
                      : '开始讲解',
                  icon: _skillId == 'quiz'
                      ? AppIcons.listChecks
                      : AppIcons.chat,
                  loading: _sending,
                  expand: false,
                  onTap: _generate,
                ),
              ),
            ],
          ),
          if (courses.isEmpty && !coursesValue.isLoading)
            Padding(
              padding: const EdgeInsets.only(top: Gap.sm),
              child: Text(
                coursesValue.hasError
                    ? '课程列表暂时没加载出来，请稍后重试。'
                    : '还没有课程。请先在课表中添加课程，再上传并解析课件。',
                style: AppText.caption.copyWith(color: c.pencil),
              ),
            ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: Gap.md),
            _LearningError(message: _error!, onRetry: _retry),
          ],
          if (_sending && _answer == null)
            const _LearningGenerating()
          else if (_answer != null)
            _buildResult(c, _answer!),
        ],
      ),
    );
  }

  /// 面板标题与收起按钮；收起不会删除普通问答消息。
  Widget _buildHeader(XueweiColors c) {
    return Row(
      children: <Widget>[
        LineIcon(AppIcons.layers, size: IconSize.md, color: c.blue),
        const SizedBox(width: Gap.sm),
        Expanded(
          child: Text('课件学习', style: AppText.cardTitle.copyWith(color: c.ink)),
        ),
        if (widget.onClose != null)
          Semantics(
            button: true,
            label: '收起学习技能',
            child: CircleIconButton(
              icon: AppIcons.x,
              size: 32,
              iconSize: 16,
              onTap: widget.onClose,
            ),
          ),
      ],
    );
  }

  /// 课程下拉框；加载中显示禁用提示，避免把未就绪列表误认为没有课程。
  Widget _buildCourseSelector(
    AsyncValue<List<Course>> coursesValue,
    List<Course> courses,
    String? selectedCourseId,
  ) {
    if (coursesValue.isLoading && courses.isEmpty) {
      return const LinearProgressIndicator(minHeight: 2);
    }
    return DropdownButtonFormField<String>(
      key: const ValueKey<String>('learning-course'),
      initialValue: selectedCourseId,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: '当前课程',
        contentPadding: EdgeInsets.symmetric(
          horizontal: Gap.md,
          vertical: Gap.sm,
        ),
      ),
      hint: const Text('请选择课程'),
      items: <DropdownMenuItem<String>>[
        for (final course in courses)
          DropdownMenuItem<String>(
            value: course.id,
            child: Text(
              course.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _sending ? null : _changeCourse,
    );
  }

  /// 根据技能渲染 quiz 题卡或 feynman 讲解与追问框。
  Widget _buildResult(XueweiColors c, LearningSkillAnswer answer) {
    final learning = answer.learning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: Gap.lg),
        Divider(height: 1, color: c.hairline),
        const SizedBox(height: Gap.lg),
        Text(
          learning.title.isEmpty ? _skill.name : learning.title,
          style: AppText.headline.copyWith(color: c.ink),
        ),
        if (learning.instruction.isNotEmpty) ...<Widget>[
          const SizedBox(height: Gap.xs),
          Text(
            learning.instruction,
            style: AppText.bodySm.copyWith(color: c.pencil, height: 1.6),
          ),
        ],
        if (answer.answer.isNotEmpty) ...<Widget>[
          const SizedBox(height: Gap.md),
          Text(
            answer.answer,
            style: AppText.body.copyWith(color: c.inkSoft, height: 1.7),
          ),
        ],
        const SizedBox(height: Gap.lg),
        if (_skillId == 'quiz')
          for (var i = 0; i < learning.questions.length; i++)
            LearningQuizCard(
              key: ValueKey<String>('quiz-${learning.questions[i].id}-$i'),
              index: i,
              question: learning.questions[i],
              courseId: answer.courseId.isNotEmpty
                  ? answer.courseId
                  : _courseId!,
              source: answer.sourceForQuestion(learning.questions[i]),
            )
        else
          _FeynmanResult(
            answer: answer,
            topicController: _followUpTopic,
            sending: _sending,
            onFollowUp: _followUp,
          ),
        if (answer.sources.isNotEmpty) ...<Widget>[
          const SizedBox(height: Gap.xs),
          Text(
            '来源均为本课已检索课件；页码由后端返回。',
            style: AppText.caption.copyWith(color: c.pencilFaint),
          ),
        ],
      ],
    );
  }
}

/// 技能选择块，使用描边和浅蓝底表达选中，不使用高饱和大色块。
class _SkillChoice extends StatelessWidget {
  const _SkillChoice({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Pressable(
      onTap: onTap,
      borderRadius: Radii.controlBr,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: Gap.sm),
        decoration: BoxDecoration(
          color: selected ? c.blueWash : c.paperElevated,
          borderRadius: Radii.controlBr,
          border: Border.all(
            color: selected ? c.blue.withValues(alpha: 0.45) : c.hairlineStrong,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            LineIcon(icon, size: 17, color: selected ? c.blue : c.pencil),
            const SizedBox(width: Gap.xs),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodySm.copyWith(
                  color: selected ? c.blue : c.inkSoft,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 生成中的真实等待状态，不展示伪造进度或虚构题目。
class _LearningGenerating extends StatelessWidget {
  const _LearningGenerating();

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Gap.xl),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: c.blue),
          ),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Text(
              '正在检索本课课件并组织练习，通常需要一些时间…',
              style: AppText.bodySm.copyWith(color: c.pencil),
            ),
          ),
        ],
      ),
    );
  }
}

/// 生成失败与重试；无已解析课件时保留后端真实说明。
class _LearningError extends StatelessWidget {
  const _LearningError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final noMaterial = message.contains('还没有可检索的课件');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(
        color: noMaterial ? c.amberWash.withValues(alpha: 0.55) : c.redWash,
        borderRadius: Radii.controlBr,
        border: Border.all(
          color: noMaterial
              ? c.amberDeep.withValues(alpha: 0.35)
              : c.red.withValues(alpha: 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              LineIcon(
                noMaterial ? AppIcons.book : AppIcons.circleAlert,
                size: 17,
                color: noMaterial ? c.amberDeep : c.red,
              ),
              const SizedBox(width: Gap.sm),
              Expanded(
                child: Text(
                  message,
                  style: AppText.bodySm.copyWith(
                    color: c.inkSoft,
                    height: 1.55,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          GhostButton(
            label: '重试',
            icon: AppIcons.refresh,
            color: noMaterial ? c.inkSoft : c.red,
            onTap: onRetry,
          ),
        ],
      ),
    );
  }
}

/// 费曼概念、检查问题和本轮追问输入。
class _FeynmanResult extends StatelessWidget {
  const _FeynmanResult({
    required this.answer,
    required this.topicController,
    required this.sending,
    required this.onFollowUp,
  });

  final LearningSkillAnswer answer;
  final TextEditingController topicController;
  final bool sending;
  final VoidCallback onFollowUp;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final guide = answer.learning.feynman;
    final concept = guide?.concept.trim() ?? '';
    final checks = guide?.checks ?? const <String>[];
    final followUpPrompt = guide?.followUpPrompt?.trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (concept.isNotEmpty)
          AppTag('概念：$concept', tone: TagTone.blue, icon: AppIcons.target),
        if (checks.isNotEmpty) ...<Widget>[
          const SizedBox(height: Gap.md),
          Text('检查一下是否讲清楚', style: AppText.bodyStrong.copyWith(color: c.ink)),
          const SizedBox(height: Gap.sm),
          for (var i = 0; i < checks.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: Gap.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '${i + 1}.',
                    style: AppText.bodySm.copyWith(color: c.blue),
                  ),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Text(
                      checks[i],
                      style: AppText.bodySm.copyWith(
                        color: c.inkSoft,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
        if (followUpPrompt.isNotEmpty) ...<Widget>[
          const SizedBox(height: Gap.xs),
          Text(
            followUpPrompt,
            style: AppText.caption.copyWith(color: c.pencil, height: 1.5),
          ),
        ],
        const SizedBox(height: Gap.lg),
        Text('写下你的理解，或继续追问', style: AppText.bodyStrong.copyWith(color: c.ink)),
        const SizedBox(height: Gap.sm),
        TextField(
          key: const ValueKey<String>('feynman-follow-up'),
          controller: topicController,
          minLines: 2,
          maxLines: 4,
          enabled: !sending,
          style: AppText.body.copyWith(color: c.ink),
          decoration: InputDecoration(
            hintText: '用自己的话解释，也可以回答上面的检查问题…',
            hintStyle: AppText.bodySm.copyWith(color: c.pencilFaint),
            filled: true,
            fillColor: c.paperSunken.withValues(alpha: 0.55),
            border: OutlineInputBorder(
              borderRadius: Radii.controlBr,
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.all(Gap.md),
          ),
        ),
        const SizedBox(height: Gap.sm),
        SecondaryButton(
          key: const ValueKey<String>('feynman-send'),
          label: sending ? '正在追问…' : '继续追问',
          icon: AppIcons.send,
          loading: sending,
          onTap: onFollowUp,
        ),
        const SizedBox(height: Gap.xs),
        Text(
          '追问只携带本轮最近 6 条文本，新讲解会替换上方结果；不会保存到普通问答历史。',
          style: AppText.caption.copyWith(color: c.pencilFaint),
        ),
      ],
    );
  }
}
