/// 学委 · 我的
///
/// 画像可查看、可修正；配额与免打扰设置；录音隐私控制。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:home_widget/home_widget.dart';
import 'package:open_filex/open_filex.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../data/remote/api_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/brand_avatar.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/local/app_preferences.dart';
import '../../data/remote/analytics_repository.dart';
import '../../domain/legal.dart';
import '../focus/focus_controller.dart';
import '../widgets/home_widget_sync.dart';

/// 我的页
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  /// 正在保存的偏好键，防止连续切换造成乱序覆盖
  final Set<String> _savingPreferences = <String>{};

  /// 数据导出进行中，避免重复发起下载。
  bool _exporting = false;

  /// 开关变化立即提交后端，并以最新用户资料为准
  Future<void> _updatePreference({
    required String key,
    required bool value,
    bool? dailyBriefing,
    bool? nightMute,
  }) async {
    if (_savingPreferences.contains(key)) return;
    setState(() => _savingPreferences.add(key));
    try {
      await ref
          .read(authRepositoryProvider)
          .updatePreferences(
            dailyBriefing: dailyBriefing,
            nightMute: nightMute,
          );
      ref.invalidate(currentUserProvider);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('设置保存失败：${apiErrorMessage(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingPreferences.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final userAsync = ref.watch(currentUserProvider);
    final user = userAsync.value;
    final usage = ref.watch(usageProvider).value;
    final hideNavLabels = ref.watch(hideNavLabelsProvider);
    final themeMode = ref.watch(themeModeProvider);
    final themeSchedule = ref.watch(themeScheduleProvider);

    return DetailScaffold(
      title: '我的',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 用户卡
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: AsyncView(
              value: userAsync,
              loading: const Skeleton(
                child: SkeletonBox(height: 96, radius: Radii.cardBr),
              ),
              builder: (u) => AppCard(
                padding: const EdgeInsets.all(Gap.xl),
                child: Row(
                  children: <Widget>[
                    CurrentUserAvatar(
                      size: 60,
                      onTap: () => showAvatarPickerSheet(context, ref),
                    ),
                    const SizedBox(width: Gap.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            u?.nickname ?? '未登录',
                            style: AppText.headline.copyWith(color: c.ink),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            u == null
                                ? ''
                                : '${u.major ?? ''} · ${u.grade ?? ''}',
                            style: AppText.caption.copyWith(color: c.pencil),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            u?.email ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.mono.copyWith(color: c.pencilFaint),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '点击头像更换形象',
                            style: AppText.caption.copyWith(color: c.blue),
                          ),
                          const SizedBox(height: Gap.xs),
                          Text(
                            '学业工具在下方“学业与专注”',
                            style: AppText.caption.copyWith(color: c.pencil),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.xxl),

          // 配额
          if (usage != null) ...<Widget>[
            _BlockTitle(title: '今日转写时长', icon: AppIcons.hourglass),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Gap.page),
              child: AppCard(
                padding: const EdgeInsets.all(Gap.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        CountUpText(
                          value: usage.usedMin,
                          style: AppText.metric.copyWith(color: c.ink),
                          suffix: ' 分钟',
                        ),
                        const Spacer(),
                        Text(
                          '共 ${usage.limitMin} 分钟',
                          style: AppText.caption.copyWith(color: c.pencil),
                        ),
                      ],
                    ),
                    const SizedBox(height: Gap.md),
                    GrowProgressBar(
                      value: usage.ratio,
                      color: usage.ratio > 0.85 ? c.red : c.blue,
                    ),
                    const SizedBox(height: Gap.md),
                    Text(
                      usage.isExhausted
                          ? '今日实时转写时长已用完，仍可先录音，稍后转写。'
                          : '仅统计实时转写；录音后上传转写不占用此时长。',
                      style: AppText.caption.copyWith(color: c.pencil),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Gap.xxl),
          ],

          // 学业与专注：全局汇总入口，不新增底部一级 Tab。
          _BlockTitle(title: '学业与专注', icon: AppIcons.graduation),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: AppCard(
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.lg,
                vertical: Gap.sm,
              ),
              child: Column(
                children: <Widget>[
                  _PrivacyAction(
                    title: '学习周报与目标',
                    subtitle: '查看真实完成、专注和复习统计，确认并追踪每周目标',
                    icon: AppIcons.target,
                    onTap: () => context.push('/weekly-review'),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _PrivacyAction(
                    title: '今晚计划',
                    subtitle: '按紧急程度安排任务，确认后逐项专注和打卡',
                    icon: AppIcons.timetable,
                    onTap: () => context.push('/study/tonight'),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _PrivacyAction(
                    title: '今日复习',
                    subtitle: '翻开问答卡，按真实评分安排下次复习',
                    icon: AppIcons.book,
                    onTap: () => context.push('/review'),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _PrivacyAction(
                    title: '错题与好题',
                    subtitle: '收藏题目，选择图片识别后核对题干和错因',
                    icon: AppIcons.scan,
                    onTap: () => context.push('/questions'),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _PrivacyAction(
                    title: '考试安排',
                    subtitle: '考试时间、地点、座位与倒计时',
                    icon: AppIcons.graduation,
                    onTap: () => context.push('/exams'),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _PrivacyAction(
                    title: '成绩与绩点',
                    subtitle: ref.watch(gradePointProvider) == null
                        ? '录入课程成绩，或按学校规则手填 5 分制绩点'
                        : '手填绩点 ${ref.watch(gradePointProvider)!.toStringAsFixed(2)} / 5.0 · 点击查看成绩汇总',
                    icon: AppIcons.calculator,
                    onTap: () => context.push('/grades'),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _PrivacyAction(
                    title: '专注番茄钟',
                    subtitle:
                        '今日已专注 ${ref.watch(todayFocusSecondsProvider) ~/ 60} 分钟 · 25 分钟专注 + 5 分钟休息',
                    icon: AppIcons.timer,
                    onTap: () => context.push('/focus'),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _PrivacyAction(
                    title: '文件工具',
                    subtitle: '扫描、OCR、PDF 合并拆分与压缩、格式转换',
                    icon: AppIcons.files,
                    onTap: () => context.push('/file-tools'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.xxl),

          // 提醒设置
          _BlockTitle(title: '提醒', icon: AppIcons.bell),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: AppCard(
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.lg,
                vertical: Gap.sm,
              ),
              child: Column(
                children: <Widget>[
                  _SwitchRow(
                    title: '早间提醒',
                    subtitle: '每天推送今日课程和待办',
                    value: user?.dailyBriefing ?? true,
                    saving: _savingPreferences.contains('briefing'),
                    onChanged: (v) => _updatePreference(
                      key: 'briefing',
                      value: v,
                      dailyBriefing: v,
                    ),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _SwitchRow(
                    title: '夜间免打扰',
                    subtitle: '22:30–07:30 暂停提醒，紧急待办除外',
                    value: user?.nightMute ?? true,
                    saving: _savingPreferences.contains('night'),
                    onChanged: (v) =>
                        _updatePreference(key: 'night', value: v, nightMute: v),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _SwitchRow(
                    title: '自动录音',
                    subtitle: '即将上线，当前需手动开始',
                    value: false,
                    onChanged: null,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.xxl),

          // 外观：仅影响当前设备，不写入账号后端。
          _BlockTitle(title: '外观', icon: AppIcons.eye),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: AppCard(
              padding: const EdgeInsets.all(Gap.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('主题', style: AppText.bodyStrong.copyWith(color: c.ink)),
                  const SizedBox(height: Gap.xs),
                  Text(
                    themeMode == AppThemeMode.scheduled
                        ? '每天 ${_minuteLabel(themeSchedule.lightStart)} 转浅色，'
                              '${_minuteLabel(themeSchedule.darkStart)} 转深色。'
                        : '跟随系统，或手动选择浅色、深色。',
                    style: AppText.caption.copyWith(color: c.pencil),
                  ),
                  const SizedBox(height: Gap.md),
                  _ThemeModeSelector(
                    value: themeMode,
                    onChanged: (mode) =>
                        ref.read(themeModeProvider.notifier).setMode(mode),
                  ),
                  if (themeMode == AppThemeMode.scheduled) ...<Widget>[
                    const SizedBox(height: Gap.md),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _ThemeTimeButton(
                            label: '白天开始',
                            time: themeSchedule.lightStart,
                            icon: AppIcons.sun,
                            onTap: () => _pickThemeTime(
                              context,
                              current: themeSchedule.lightStart,
                              title: '几点开始浅色？',
                              onSelected: (minute) => ref
                                  .read(themeScheduleProvider.notifier)
                                  .setTimes(lightStart: minute),
                            ),
                          ),
                        ),
                        const SizedBox(width: Gap.md),
                        Expanded(
                          child: _ThemeTimeButton(
                            label: '夜晚开始',
                            time: themeSchedule.darkStart,
                            icon: AppIcons.moon,
                            onTap: () => _pickThemeTime(
                              context,
                              current: themeSchedule.darkStart,
                              title: '几点开始深色？',
                              onSelected: (minute) => ref
                                  .read(themeScheduleProvider.notifier)
                                  .setTimes(darkStart: minute),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  Divider(color: c.hairline, height: Gap.xxl),
                  _PrivacyAction(
                    title: '首页视觉实验',
                    subtitle: '对比 A 纸感流式与 B Bento 工作台，本机保存选择',
                    icon: AppIcons.layers,
                    onTap: () => context.push('/visual-experiment'),
                  ),
                  Divider(color: c.hairline, height: Gap.lg),
                  GhostButton(
                    label: '添加桌面小组件',
                    icon: AppIcons.layers,
                    color: c.blue,
                    onTap: _pinHomeWidget,
                  ),
                  const SizedBox(height: Gap.sm),
                  _SwitchRow(
                    title: '隐藏导航文字',
                    subtitle: '仅显示图标，长按可查看名称',
                    value: hideNavLabels,
                    onChanged: (value) async {
                      await ref
                          .read(hideNavLabelsProvider.notifier)
                          .setHidden(value);
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.xxl),

          // 隐私
          _BlockTitle(title: '隐私', icon: AppIcons.shield),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: AppCard(
              padding: const EdgeInsets.all(Gap.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  ...<String>['录音和纪要仅自己可见。', '录音原声保存 90 天，文字和纪要会保留。'].map(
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
                  const SizedBox(height: Gap.md),
                  Divider(color: c.hairline, height: 1),
                  _PrivacyAction(
                    title: '学习偏好记忆',
                    subtitle: '查看助手记住的学习习惯，可修改、关闭或清空',
                    icon: AppIcons.sparkle,
                    onTap: () => context.push('/learning-memory'),
                  ),
                  Divider(color: c.hairline, height: 1),
                  _PrivacyAction(
                    title: '用户协议',
                    subtitle: '查看服务条款',
                    icon: AppIcons.doc,
                    onTap: () => context.push(
                      '/legal/documents/${LegalDocumentType.terms.apiValue}',
                    ),
                  ),
                  _PrivacyAction(
                    title: '隐私政策',
                    subtitle: '了解数据如何使用和保存',
                    icon: AppIcons.shield,
                    onTap: () => context.push(
                      '/legal/documents/${LegalDocumentType.privacy.apiValue}',
                    ),
                  ),
                  _PrivacyAction(
                    title: '导出我的数据',
                    subtitle: _exporting ? '正在导出…' : '下载账号数据副本',
                    icon: AppIcons.download,
                    busy: _exporting,
                    onTap: _exporting ? null : _exportData,
                  ),
                  _PrivacyAction(
                    title: '注销账号',
                    subtitle: '账号和数据删除后无法恢复',
                    icon: AppIcons.trash,
                    dangerous: true,
                    onTap: _confirmPermanentDeletion,
                  ),
                  const SizedBox(height: Gap.sm),
                  GhostButton(
                    label: '查看全部纪要',
                    icon: AppIcons.doc,
                    color: c.blue,
                    onTap: () => context.push('/record/minutes'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.xxl),

          // 退出
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.page),
            child: SecondaryButton(
              label: '退出登录',
              icon: AppIcons.logout,
              onTap: () async {
                // 先尝试以当前账号发送遗留事件，失败则保留到下次登录重试。
                await ref.read(analyticsRepositoryProvider).flush();
                await ref.read(authRepositoryProvider).signOut();
                await clearHomeWidgetSummary();
                ref.read(legalGateProvider.notifier).reset();
                ref.read(authStateProvider.notifier).setSignedIn(false);
                ref.invalidate(currentUserProvider);
                if (context.mounted) context.go('/login');
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 下载账号数据并交给系统应用打开；下载失败时不显示成功提示。
  Future<void> _exportData() async {
    setState(() => _exporting = true);
    try {
      final path = await ref.read(authRepositoryProvider).exportAccountData();
      final result = await OpenFilex.open(path);
      if (!mounted) return;
      if (result.type == ResultType.done) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('数据导出文件已下载并打开')));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导出文件已下载，但暂时没有应用可打开。文件位置：$path')),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('数据导出失败：${apiErrorMessage(error)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// 打开独立的永久注销确认；成功后才清除本地登录态并回到登录页。
  Future<void> _confirmPermanentDeletion() async {
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _PermanentDeleteDialog(),
    );
    if (deleted != true || !mounted) return;
    await clearHomeWidgetSummary();
    ref.read(legalGateProvider.notifier).reset();
    ref.read(authStateProvider.notifier).setSignedIn(false);
    ref.invalidate(currentUserProvider);
    ref.invalidate(legalStatusProvider);
    if (mounted) context.go('/login');
  }

  /// 调起系统的“添加到主屏幕”确认；部分桌面不支持时提示手动添加。
  Future<void> _pinHomeWidget() async {
    try {
      final supported = await HomeWidget.isRequestPinWidgetSupported() ?? false;
      if (!mounted) return;
      if (!supported) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('长按桌面空白处，选择“小组件”，再找到“学委”就能添加。')),
        );
        return;
      }
      await HomeWidget.requestPinWidget(androidName: kHomeWidgetProviderName);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('暂时无法自动添加，可以长按桌面，从小组件列表里选择“学委”。')),
        );
      }
    }
  }

  /// 打开系统时间选择器，并把选择结果换算成当天分钟数。
  Future<void> _pickThemeTime(
    BuildContext context, {
    required int current,
    required String title,
    required ValueChanged<int> onSelected,
  }) async {
    final initial = TimeOfDay(hour: current ~/ 60, minute: current % 60);
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: title,
    );
    if (picked != null) {
      onSelected(picked.hour * 60 + picked.minute);
    }
  }

  /// 将分钟数显示为 HH:mm。
  String _minuteLabel(int minute) {
    final hour = (minute ~/ 60).toString().padLeft(2, '0');
    final value = (minute % 60).toString().padLeft(2, '0');
    return '$hour:$value';
  }
}

/// 隐私区域的操作行；危险操作使用红色，但不与普通退出登录混用。
class _PrivacyAction extends StatelessWidget {
  const _PrivacyAction({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.dangerous = false,
    this.busy = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback? onTap;
  final bool dangerous;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final tint = dangerous ? c.red : c.blue;

    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Gap.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            LineIcon(icon, size: IconSize.md, color: tint),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: AppText.bodyStrong.copyWith(
                      color: dangerous ? c.red : c.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: AppText.caption.copyWith(color: c.pencil),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.sm),
            if (busy)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: c.blue),
              )
            else
              LineIcon(AppIcons.chevronRight, size: 16, color: c.pencilFaint),
          ],
        ),
      ),
    );
  }
}

/// 永久注销对话框：必须验证密码并输入固定短语，成功后返回 true。
class _PermanentDeleteDialog extends ConsumerStatefulWidget {
  const _PermanentDeleteDialog();

  @override
  ConsumerState<_PermanentDeleteDialog> createState() =>
      _PermanentDeleteDialogState();
}

class _PermanentDeleteDialogState
    extends ConsumerState<_PermanentDeleteDialog> {
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirmation = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;
  String? _error;

  /// 固定确认短语，必须与后端契约完全一致。
  static const String requiredConfirmation = 'PERMANENT_DELETE';

  /// 两项都填写且短语完全匹配时才允许提交。
  bool get _canSubmit =>
      _password.text.isNotEmpty &&
      _confirmation.text.trim() == requiredConfirmation &&
      !_submitting;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  /// 调用永久注销接口；不会调用可恢复的 DELETE /account。
  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .deletePermanently(
            password: _password.text,
            confirmation: requiredConfirmation,
          );
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return AlertDialog(
      backgroundColor: c.paperElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: Radii.sheetBr),
      title: Row(
        children: <Widget>[
          LineIcon(AppIcons.alert, color: c.red, size: IconSize.md),
          const SizedBox(width: Gap.sm),
          const Expanded(child: Text('永久注销账号？')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '此操作不可恢复。课程、录音、转写、纪要、待办和文件等账号数据将被删除；'
              '备份中的数据会按保留周期到期清理。\n\n'
              '这不是“停用账号”，注销后无法恢复。请输入登录密码和 '
              '$requiredConfirmation 以确认。',
              style: AppText.bodySm.copyWith(color: c.inkSoft, height: 1.6),
            ),
            const SizedBox(height: Gap.lg),
            TextField(
              controller: _password,
              obscureText: _obscure,
              enabled: !_submitting,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: '登录密码',
                suffixIcon: IconButton(
                  tooltip: _obscure ? '显示密码' : '隐藏密码',
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: LineIcon(AppIcons.eye, size: 18, color: c.pencil),
                ),
              ),
            ),
            const SizedBox(height: Gap.md),
            TextField(
              controller: _confirmation,
              enabled: !_submitting,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: '输入 PERMANENT_DELETE',
                hintText: requiredConfirmation,
              ),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: Gap.md),
              Text(_error!, style: AppText.caption.copyWith(color: c.red)),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _submitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.red),
          onPressed: _canSubmit ? _submit : null,
          child: Text(_submitting ? '正在注销…' : '确认永久注销'),
        ),
      ],
    );
  }
}

/// 主题四选一：跟随系统、定时、浅色、深色。
class _ThemeModeSelector extends StatelessWidget {
  const _ThemeModeSelector({required this.value, required this.onChanged});

  final AppThemeMode value;
  final ValueChanged<AppThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    const options = <(AppThemeMode, String, IconData)>[
      (AppThemeMode.system, '跟随系统', AppIcons.settings),
      (AppThemeMode.scheduled, '定时', AppIcons.clock),
      (AppThemeMode.light, '浅色', AppIcons.sun),
      (AppThemeMode.dark, '深色', AppIcons.moon),
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.paperSunken,
        borderRadius: Radii.buttonBr,
      ),
      child: Row(
        children: <Widget>[
          for (final option in options)
            Expanded(
              child: Pressable(
                onTap: () => onChanged(option.$1),
                enableRipple: false,
                borderRadius: Radii.controlBr,
                child: AnimatedContainer(
                  duration: Motion.fast,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == option.$1
                        ? c.paperElevated
                        : Colors.transparent,
                    borderRadius: Radii.controlBr,
                    boxShadow: value == option.$1
                        ? Shadows.cardFor(Theme.of(context).brightness, c.ink)
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      LineIcon(
                        option.$3,
                        size: 14,
                        color: value == option.$1 ? c.blue : c.pencil,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        option.$2,
                        style: AppText.label.copyWith(
                          color: value == option.$1 ? c.blue : c.pencil,
                          fontWeight: value == option.$1
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 定时主题的开始时间按钮。
class _ThemeTimeButton extends StatelessWidget {
  const _ThemeTimeButton({
    required this.label,
    required this.time,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final int time;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final hhmm =
        '${(time ~/ 60).toString().padLeft(2, '0')}:${(time % 60).toString().padLeft(2, '0')}';

    return AppCard(
      elevated: false,
      color: c.paperSunken,
      padding: const EdgeInsets.symmetric(horizontal: Gap.md, vertical: Gap.md),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          LineIcon(icon, size: IconSize.md, color: c.blue),
          const SizedBox(width: Gap.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(label, style: AppText.caption.copyWith(color: c.pencil)),
                const SizedBox(height: 2),
                Text(
                  hhmm,
                  style: AppText.metric.copyWith(fontSize: 20, color: c.ink),
                ),
              ],
            ),
          ),
          LineIcon(AppIcons.chevronRight, size: 16, color: c.pencil),
        ],
      ),
    );
  }
}

/// 区块标题
class _BlockTitle extends StatelessWidget {
  const _BlockTitle({required this.title, required this.icon});

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.md),
      child: Row(
        children: <Widget>[
          LineIcon(icon, size: IconSize.sm, color: c.blue),
          const SizedBox(width: Gap.sm),
          Text(
            title,
            style: AppText.caption.copyWith(
              color: c.pencil,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// 开关行
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.saving = false,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// 正在保存时显示小转圈，避免重复操作。
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Gap.md),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppText.bodyStrong.copyWith(color: c.ink)),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ],
            ),
          ),
          const SizedBox(width: Gap.md),
          if (saving)
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: c.blue),
            )
          else
            _XueweiSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// 开关：圆点弹性滑动
class _XueweiSwitch extends StatelessWidget {
  const _XueweiSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final enabled = onChanged != null;

    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: GestureDetector(
        onTap: enabled ? () => onChanged!(!value) : null,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: AnimatedContainer(
              duration: Motion.base,
              curve: Curves2.inOut,
              width: 44,
              height: 25,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: value ? c.blue : c.paperSunken,
                borderRadius: Radii.pillBr,
                border: Border.all(color: value ? c.blue : c.hairlineStrong),
              ),
              child: AnimatedAlign(
                duration: Motion.base,
                curve: Curves.easeOutBack,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: c.paperElevated,
                    shape: BoxShape.circle,
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: c.ink.withValues(alpha: 0.16),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
