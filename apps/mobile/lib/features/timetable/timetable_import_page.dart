/// 学委 · 课表导入
///
/// 截图 OCR → 解析成结构化课表 → 用户逐格确认。
/// 不追求全自动对接教务系统，先把「OCR + 人工校正」这条路做顺。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import '../../data/remote/api_client.dart';
import '../../domain/models.dart';
import '../../domain/repositories.dart';

/// 导入方式
enum ImportMethod {
  ocr('截图识别', '选图片后核对', AppIcons.camera),
  manual('手动添加', '自己填一下', AppIcons.plus),
  excel('Excel 导入', '解析后确认', AppIcons.upload);

  const ImportMethod(this.label, this.hint, this.icon);

  final String label;
  final String hint;
  final IconData icon;
}

/// 课表导入页
class TimetableImportPage extends ConsumerStatefulWidget {
  const TimetableImportPage({super.key});

  @override
  ConsumerState<TimetableImportPage> createState() =>
      _TimetableImportPageState();
}

class _TimetableImportPageState extends ConsumerState<TimetableImportPage> {
  ImportMethod _method = ImportMethod.ocr;
  bool _parsing = false;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return DetailScaffold(
      title: '导入课表',
      subtitle: '导入课程和上课时间，之后可随时修改',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < ImportMethod.values.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gap.md),
                    child: FadeUpIn(
                      index: i,
                      child: _MethodTile(
                        method: ImportMethod.values[i],
                        selected: _method == ImportMethod.values[i],
                        onTap: () =>
                            setState(() => _method = ImportMethod.values[i]),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Gap.xl),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: AppCard(
              elevated: false,
              color: c.paperSunken,
              padding: const EdgeInsets.all(Gap.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      LineIcon(
                        AppIcons.alert,
                        size: IconSize.md,
                        color: c.amberDeep,
                      ),
                      const SizedBox(width: Gap.sm),
                      Text(
                        '课表会按这四项整理',
                        style: AppText.bodyStrong.copyWith(color: c.ink),
                      ),
                    ],
                  ),
                  const SizedBox(height: Gap.md),
                  ...<String>[
                    '单双周分开选，单周课和双周课不会混在一起',
                    '连堂课可以一次填写开始到结束的节次',
                    '老师和教室可以一起记下，找课时更方便',
                    '教学周和日期对应好了，左右滑就能翻周',
                  ].map(
                    (line) => Padding(
                      padding: const EdgeInsets.only(bottom: Gap.sm),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          LineIcon(
                            AppIcons.check,
                            size: 13,
                            color: c.green,
                            strokeWidth: 2.4,
                          ),
                          const SizedBox(width: Gap.sm),
                          Expanded(
                            child: Text(
                              line,
                              style: AppText.caption.copyWith(color: c.inkSoft),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.xl),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: PrimaryButton(
              label: switch (_method) {
                ImportMethod.ocr => _parsing ? '正在识别…' : '选择课表截图',
                ImportMethod.manual => '手动添加课程',
                ImportMethod.excel => _parsing ? '正在解析…' : '选择 Excel / CSV 文件',
              },
              icon: _method.icon,
              loading: _parsing,
              onTap: _parsing ? null : () => _start(context),
            ),
          ),
        ],
      ),
    );
  }

  void _start(BuildContext context) {
    switch (_method) {
      case ImportMethod.manual:
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: XueweiColors.of(context).paperElevated,
          showDragHandle: true,
          builder: (_) => const _ManualCourseSheet(),
        );
      case ImportMethod.ocr:
        _pickAndRecognize(image: true);
      case ImportMethod.excel:
        _pickAndRecognize(image: false);
    }
  }

  /// 选择图片或表格并上传识别；候选为空时展示后端警告，不伪造课程。
  Future<void> _pickAndRecognize({required bool image}) async {
    final result = await FilePicker.platform.pickFiles(
      type: image ? FileType.image : FileType.custom,
      allowedExtensions: image ? null : const ['xlsx', 'csv'],
      withData: false,
    );
    final path = result?.files.single.path;
    if (path == null || !mounted) return;
    setState(() => _parsing = true);
    try {
      final repo = ref.read(timetableRepositoryProvider);
      final candidates = image
          ? await repo.recognizeImage(path)
          : await repo.importSpreadsheet(path);
      if (!mounted) return;
      if (candidates.courses.isEmpty) {
        final warning = candidates.warnings.isEmpty
            ? '没有识别到完整课程，请改用手动添加。'
            : candidates.warnings.join('\n');
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('未识别到可导入的课程'),
            content: Text(warning),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
        return;
      }
      final imported = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: XueweiColors.of(context).paperElevated,
        showDragHandle: true,
        builder: (_) => _CandidateImportSheet(candidates: candidates),
      );
      if (imported == true && mounted) {
        ref
          ..invalidate(coursesProvider)
          ..invalidate(courseMapProvider)
          ..invalidate(weekSessionsProvider)
          ..invalidate(todaySessionsProvider);
        Navigator.of(context).pop();
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('识别失败：${apiErrorMessage(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }
}

/// OCR/Excel 候选确认列表；识别结果只读展示，导入后仍可在课表中调整。
class _CandidateImportSheet extends ConsumerStatefulWidget {
  const _CandidateImportSheet({required this.candidates});

  final TimetableCandidates candidates;

  @override
  ConsumerState<_CandidateImportSheet> createState() =>
      _CandidateImportSheetState();
}

class _CandidateImportSheetState extends ConsumerState<_CandidateImportSheet> {
  late final List<bool> _selected = List<bool>.filled(
    widget.candidates.courses.length,
    true,
  );
  bool _saving = false;

  /// 只导入用户勾选的课程，后端会再次校验字段与周次。
  Future<void> _import() async {
    setState(() => _saving = true);
    try {
      final courses = <Map<String, dynamic>>[];
      for (var i = 0; i < widget.candidates.courses.length; i++) {
        if (_selected[i]) courses.add(widget.candidates.courses[i]);
      }
      if (courses.isEmpty) {
        Navigator.of(context).pop(false);
        return;
      }
      await ref
          .read(timetableRepositoryProvider)
          .importCandidates(widget.candidates.semesterId, courses);
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入失败：${apiErrorMessage(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final courses = widget.candidates.courses;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Gap.xl,
          0,
          Gap.xl,
          Gap.xl + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('核对识别结果', style: AppText.headline.copyWith(color: c.ink)),
            const SizedBox(height: Gap.xs),
            Text(
              '勾选要导入的课程。看不清的字段不会自动猜测，导入后可再调整。',
              style: AppText.caption.copyWith(color: c.pencil),
            ),
            if (widget.candidates.warnings.isNotEmpty) ...<Widget>[
              const SizedBox(height: Gap.md),
              Text(
                widget.candidates.warnings.join('\n'),
                style: AppText.caption.copyWith(color: c.amberDeep),
              ),
            ],
            const SizedBox(height: Gap.md),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: courses.length,
                itemBuilder: (context, index) {
                  final course = courses[index];
                  final sessions = course['sessions'] as List? ?? const [];
                  return CheckboxListTile(
                    value: _selected[index],
                    onChanged: _saving
                        ? null
                        : (value) =>
                              setState(() => _selected[index] = value ?? false),
                    title: Text(course['name']?.toString() ?? '未命名课程'),
                    subtitle: Text(
                      '${course['teacher'] ?? '老师未知'} · '
                      '${course['room'] ?? '教室未知'} · ${sessions.length} 个课次',
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: Gap.md),
            PrimaryButton(
              label: _saving ? '正在导入…' : '确认导入课表',
              icon: AppIcons.check,
              loading: _saving,
              onTap: _saving ? null : _import,
            ),
          ],
        ),
      ),
    );
  }
}

/// 手动添加课程表单
class _ManualCourseSheet extends ConsumerStatefulWidget {
  const _ManualCourseSheet();

  @override
  ConsumerState<_ManualCourseSheet> createState() => _ManualCourseSheetState();
}

class _ManualCourseSheetState extends ConsumerState<_ManualCourseSheet> {
  final _nameController = TextEditingController();
  final _teacherController = TextEditingController();
  final _roomController = TextEditingController();
  int _weekday = 1;
  int _start = 1;
  int _end = 2;
  WeekType _weekType = WeekType.all;
  bool _saving = false;

  /// 节次对应的上下课时间，与学校作息保持一致
  static const _startTimes = <String>[
    '08:00',
    '08:55',
    '10:00',
    '10:55',
    '14:00',
    '14:55',
    '16:00',
    '16:55',
  ];
  static const _endTimes = <String>[
    '08:45',
    '09:40',
    '10:45',
    '11:40',
    '14:45',
    '15:40',
    '16:45',
    '17:40',
  ];

  @override
  void dispose() {
    _nameController.dispose();
    _teacherController.dispose();
    _roomController.dispose();
    super.dispose();
  }

  /// 校验并保存课程与课次，成功后关闭所有导入页回到课表
  Future<void> _save() async {
    final name = _nameController.text.trim();
    final room = _roomController.text.trim();
    if (name.isEmpty || room.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请填写课程名称和教室')));
      return;
    }
    if (_end < _start) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('结束节次不能早于开始节次')));
      return;
    }

    setState(() => _saving = true);
    try {
      final id = 'c_manual_${DateTime.now().microsecondsSinceEpoch}';
      final shortName = name.length <= 4 ? name : name.substring(0, 4);
      final course = Course(
        id: id,
        name: name,
        shortName: shortName,
        teacher: _teacherController.text.trim().isEmpty
            ? '待补充'
            : _teacherController.text.trim(),
        room: room,
        colorIndex: DateTime.now().millisecond % CoursePalette.light.length,
        credits: 0,
      );
      final session = CourseSession(
        id: 's_manual_${DateTime.now().microsecondsSinceEpoch}',
        courseId: id,
        weekday: _weekday,
        periodStart: _start,
        periodEnd: _end,
        startTime: _startTimes[_start - 1],
        endTime: _endTimes[_end - 1],
        weekType: _weekType,
      );
      await ref.read(timetableRepositoryProvider).addCourse(course, [session]);
      ref
        ..invalidate(coursesProvider)
        ..invalidate(courseMapProvider)
        ..invalidate(weekSessionsProvider)
        ..invalidate(todaySessionsProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已添加「$name」')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.xl + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('添加课程', style: AppText.headline.copyWith(color: c.ink)),
            const SizedBox(height: Gap.lg),
            _Field(label: '课程名称', controller: _nameController, hint: '如：线性代数'),
            const SizedBox(height: Gap.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: _Field(
                    label: '老师（选填）',
                    controller: _teacherController,
                    hint: '如：王老师',
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: _Field(
                    label: '教室',
                    controller: _roomController,
                    hint: '如：A208',
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.lg),
            Text('星期', style: AppText.caption.copyWith(color: c.pencil)),
            const SizedBox(height: Gap.sm),
            Wrap(
              spacing: Gap.xs,
              children: <Widget>[
                for (var d = 1; d <= 7; d++)
                  ChoiceChip(
                    label: Text('周${'一二三四五六日'[d - 1]}'),
                    selected: _weekday == d,
                    onSelected: (_) => setState(() => _weekday = d),
                  ),
              ],
            ),
            const SizedBox(height: Gap.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: _PeriodDropdown(
                    label: '开始节次',
                    value: _start,
                    onChanged: (v) => setState(() {
                      _start = v;
                      if (_end < v) _end = v;
                    }),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: _PeriodDropdown(
                    label: '结束节次',
                    value: _end,
                    items: <int>[for (var p = _start; p <= 8; p++) p],
                    onChanged: (v) => setState(() => _end = v),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: _PeriodDropdown(
                    label: '周次',
                    value: _weekType.index,
                    items: const [0, 1, 2],
                    itemLabels: const ['全周', '单周', '双周'],
                    onChanged: (v) =>
                        setState(() => _weekType = WeekType.values[v]),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.xl),
            PrimaryButton(
              label: _saving ? '保存中…' : '保存到课表',
              icon: AppIcons.check,
              loading: _saving,
              onTap: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}

/// 表单文本输入
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.hint,
  });

  final String label;
  final TextEditingController controller;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: AppText.caption.copyWith(color: c.pencil)),
        const SizedBox(height: Gap.xs),
        TextField(
          controller: controller,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(hintText: hint),
        ),
      ],
    );
  }
}

/// 节次 / 周次下拉选择
class _PeriodDropdown extends StatelessWidget {
  const _PeriodDropdown({
    required this.label,
    required this.value,
    required this.onChanged,
    this.items = const [1, 2, 3, 4, 5, 6, 7, 8],
    this.itemLabels,
  });

  final String label;
  final int value;
  final List<int> items;
  final List<String>? itemLabels;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: AppText.caption.copyWith(color: c.pencil)),
        const SizedBox(height: Gap.xs),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: Gap.md),
          decoration: BoxDecoration(
            color: c.paperSunken,
            borderRadius: Radii.controlBr,
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: value,
              isExpanded: true,
              items: <DropdownMenuItem<int>>[
                for (var i = 0; i < items.length; i++)
                  DropdownMenuItem<int>(
                    value: items[i],
                    child: Text(
                      itemLabels?[i] ?? '第 ${items[i]} 节',
                      style: AppText.bodySm.copyWith(color: c.ink),
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// 导入方式卡片
class _MethodTile extends StatelessWidget {
  const _MethodTile({
    required this.method,
    required this.selected,
    required this.onTap,
  });

  final ImportMethod method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return AppCard(
      padding: const EdgeInsets.all(Gap.lg),
      onTap: onTap,
      borderColor: selected ? c.blue : c.hairline,
      borderWidth: selected ? 1.5 : 1,
      child: Row(
        children: <Widget>[
          AnimatedContainer(
            duration: Motion.fast,
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: selected ? c.blue : c.paperSunken,
              borderRadius: Radii.controlBr,
            ),
            child: Center(
              child: LineIcon(
                method.icon,
                size: IconSize.md,
                color: selected ? c.onBlue : c.pencil,
              ),
            ),
          ),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  method.label,
                  style: AppText.cardTitle.copyWith(color: c.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  method.hint,
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ],
            ),
          ),
          AnimatedScale(
            duration: Motion.base,
            curve: Curves.easeOutBack,
            scale: selected ? 1 : 0,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: c.blue,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Center(
                child: LineIcon(
                  AppIcons.check,
                  size: 14,
                  color: Colors.white,
                  strokeWidth: 2.6,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
