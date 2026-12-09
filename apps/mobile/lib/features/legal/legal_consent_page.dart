/// 首次登录或协议版本更新时的强制确认页。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../data/remote/api_client.dart';
import '../../domain/legal.dart';

/// 协议确认入口；根据门禁状态显示加载、失败或确认表单。
class LegalGatePage extends ConsumerStatefulWidget {
  const LegalGatePage({super.key});

  @override
  ConsumerState<LegalGatePage> createState() => _LegalGatePageState();
}

class _LegalGatePageState extends ConsumerState<LegalGatePage> {
  Timer? _retryTimer;
  int _retryAttempt = 0;

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  /// 网络错误后有限次自动重试，避免每次都要求用户手动点“重新检查”。
  void _scheduleRetryIfNeeded(AsyncValue<LegalStatus>? gate) {
    if (gate == null || gate.isLoading || !gate.hasError) return;
    if (_retryTimer?.isActive ?? false) return;
    if (_retryAttempt >= 2) return;
    _retryAttempt++;
    final delay = Duration(seconds: _retryAttempt * 3);
    _retryTimer = Timer(delay, () {
      if (mounted) ref.read(legalGateProvider.notifier).check();
    });
  }

  @override
  Widget build(BuildContext context) {
    final gate = ref.watch(legalGateProvider);
    final status = gate?.value;
    _scheduleRetryIfNeeded(gate);

    if (status != null && !status.needsAcceptance) {
      _retryAttempt = 0;
      return const SizedBox.shrink();
    }
    if (status != null && status.needsAcceptance) {
      _retryAttempt = 0;
      return LegalConsentPage(status: status);
    }

    final c = XueweiColors.of(context);
    final error = gate?.error;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(Gap.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const XueweiAvatar(size: 64, label: '学', showRing: true),
                  const SizedBox(height: Gap.xxl),
                  if (gate?.isLoading ?? false || gate == null) ...<Widget>[
                    CircularProgressIndicator(color: c.blue),
                    const SizedBox(height: Gap.lg),
                    Text(
                      '正在检查协议确认状态…',
                      style: AppText.bodySm.copyWith(color: c.pencil),
                    ),
                  ] else ...<Widget>[
                    LineIcon(
                      AppIcons.circleAlert,
                      size: IconSize.lg,
                      color: c.red,
                    ),
                    const SizedBox(height: Gap.md),
                    Text(
                      '暂时无法检查协议状态',
                      style: AppText.headline.copyWith(color: c.ink),
                    ),
                    const SizedBox(height: Gap.sm),
                    Text(
                      apiErrorMessage(error ?? '请检查网络后重试'),
                      textAlign: TextAlign.center,
                      style: AppText.bodySm.copyWith(color: c.pencil),
                    ),
                    const SizedBox(height: Gap.xl),
                    PrimaryButton(
                      label: '重新检查',
                      icon: AppIcons.refresh,
                      onTap: () {
                        _retryAttempt = 0;
                        ref.read(legalGateProvider.notifier).check();
                      },
                    ),
                    const SizedBox(height: Gap.sm),
                    GhostButton(
                      label: '退出当前账号',
                      icon: AppIcons.logout,
                      color: c.pencil,
                      onTap: () => _signOut(context, ref),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 协议检查持续失败时允许退出，避免用户被困在启动页。
  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    await ref.read(authRepositoryProvider).signOut();
    ref.read(legalGateProvider.notifier).reset();
    ref.read(authStateProvider.notifier).setSignedIn(false);
    ref.invalidate(currentUserProvider);
    if (context.mounted) context.go('/login');
  }
}

/// 主动勾选协议、选择年龄段并提交确认。
class LegalConsentPage extends ConsumerStatefulWidget {
  const LegalConsentPage({super.key, required this.status});

  /// 后端返回的最新版本和已有年龄段。
  final LegalStatus status;

  @override
  ConsumerState<LegalConsentPage> createState() => _LegalConsentPageState();
}

class _LegalConsentPageState extends ConsumerState<LegalConsentPage> {
  String? _ageGroup;
  bool _guardianConfirmed = false;
  bool _agreed = false;
  bool _submitting = false;
  String? _error;

  /// 年龄段选项；值与后端契约保持一致。
  static const List<({String value, String title, String subtitle})> _ages =
      <({String value, String title, String subtitle})>[
        (value: 'adult', title: '已满 18 周岁', subtitle: '可独立确认协议'),
        (value: 'minor_14_17', title: '14–17 周岁', subtitle: '请根据实际情况完成监护人告知'),
        (value: 'under_14', title: '未满 14 周岁', subtitle: '必须由监护人阅读并同意'),
      ];

  /// 当前选择是否满足提交条件。
  bool get _canSubmit =>
      _agreed &&
      _ageGroup != null &&
      (_ageGroup != 'under_14' || _guardianConfirmed) &&
      !_submitting;

  /// 打开公开协议页；协议页不要求已经接受当前版本。
  void _openDocument(LegalDocumentType type) {
    context.push('/legal/${type.apiValue}');
  }

  /// 提交两份协议版本与年龄/监护人声明，成功后由路由门禁放行。
  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(legalRepositoryProvider)
          .accept(
            termsVersion: widget.status.versionFor('terms'),
            privacyVersion: widget.status.versionFor('privacy'),
            ageGroup: _ageGroup!,
            guardianConfirmed: _guardianConfirmed,
          );
      ref.read(legalGateProvider.notifier).complete(result);
      ref.invalidate(legalStatusProvider);
      if (!mounted) return;
      if (result.needsAcceptance) {
        setState(() => _error = '仍有协议尚未确认，请重试');
      } else {
        context.go('/assistant');
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = apiErrorMessage(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: c.paper,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  Gap.page,
                  Gap.xxl,
                  Gap.page,
                  Gap.xxxl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const XueweiAvatar(size: 56, label: '学', showRing: true),
                    const SizedBox(height: Gap.xl),
                    Text(
                      '使用前，请确认协议',
                      style: AppText.display.copyWith(color: c.ink),
                    ),
                    const SizedBox(height: Gap.sm),
                    Text(
                      '协议版本可能随内测更新。请阅读并主动勾选同意后继续使用。',
                      style: AppText.bodySm.copyWith(color: c.pencil),
                    ),
                    const SizedBox(height: Gap.xl),
                    AppCard(
                      padding: const EdgeInsets.all(Gap.lg),
                      child: Column(
                        children: <Widget>[
                          _DocumentLink(
                            type: LegalDocumentType.terms,
                            version: widget.status.versionFor('terms'),
                            onTap: () => _openDocument(LegalDocumentType.terms),
                          ),
                          Divider(color: c.hairline, height: Gap.xl),
                          _DocumentLink(
                            type: LegalDocumentType.privacy,
                            version: widget.status.versionFor('privacy'),
                            onTap: () =>
                                _openDocument(LegalDocumentType.privacy),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: Gap.xxl),
                    Text(
                      '请选择你的年龄段',
                      style: AppText.bodyStrong.copyWith(color: c.ink),
                    ),
                    const SizedBox(height: Gap.md),
                    for (final age in _ages) ...<Widget>[
                      _AgeOption(
                        title: age.title,
                        subtitle: age.subtitle,
                        selected: _ageGroup == age.value,
                        onTap: _submitting
                            ? null
                            : () => setState(() {
                                _ageGroup = age.value;
                                if (age.value != 'under_14') {
                                  _guardianConfirmed = false;
                                }
                              }),
                      ),
                      const SizedBox(height: Gap.sm),
                    ],
                    if (_ageGroup == 'under_14') ...<Widget>[
                      const SizedBox(height: Gap.sm),
                      _CheckRow(
                        value: _guardianConfirmed,
                        enabled: !_submitting,
                        text: '我是监护人，或已由监护人阅读并同意上述协议及个人信息处理规则。',
                        onChanged: (value) =>
                            setState(() => _guardianConfirmed = value),
                      ),
                    ],
                    const SizedBox(height: Gap.lg),
                    _CheckRow(
                      value: _agreed,
                      enabled: !_submitting,
                      text: '我已阅读并同意《用户协议》和《隐私政策》，所填年龄段真实。',
                      onChanged: (value) => setState(() => _agreed = value),
                    ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: Gap.md),
                      Text(
                        _error!,
                        style: AppText.caption.copyWith(color: c.red),
                      ),
                    ],
                    const SizedBox(height: Gap.xl),
                    PrimaryButton(
                      label: _submitting ? '正在提交…' : '同意并继续',
                      loading: _submitting,
                      onTap: _canSubmit ? _submit : null,
                    ),
                    const SizedBox(height: Gap.md),
                    Center(
                      child: TextButton(
                        onPressed: _submitting
                            ? null
                            : () => _signOut(context, ref),
                        child: Text(
                          '退出当前账号',
                          style: AppText.caption.copyWith(color: c.pencil),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 确认页退出登录，同时清理门禁和当前用户缓存。
  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    await ref.read(authRepositoryProvider).signOut();
    ref.read(legalGateProvider.notifier).reset();
    ref.read(authStateProvider.notifier).setSignedIn(false);
    ref.invalidate(currentUserProvider);
    if (context.mounted) context.go('/login');
  }
}

/// 协议链接行，展示当前需确认的版本号。
class _DocumentLink extends StatelessWidget {
  const _DocumentLink({
    required this.type,
    required this.version,
    required this.onTap,
  });

  /// 文档类型。
  final LegalDocumentType type;

  /// 后端要求的版本。
  final String version;

  /// 点击阅读全文。
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Pressable(
      onTap: onTap,
      child: Row(
        children: <Widget>[
          LineIcon(AppIcons.doc, size: IconSize.md, color: c.blue),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '《${type.displayName}》',
                  style: AppText.bodyStrong.copyWith(color: c.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  '版本 $version · 点击阅读全文',
                  style: AppText.caption.copyWith(color: c.pencil),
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

/// 年龄段单选项。
class _AgeOption extends StatelessWidget {
  const _AgeOption({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      elevated: false,
      padding: const EdgeInsets.all(Gap.md),
      color: selected ? c.blueWash : c.paperSunken,
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_off,
            size: 20,
            color: selected ? c.blue : c.pencilFaint,
          ),
          const SizedBox(width: Gap.md),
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
        ],
      ),
    );
  }
}

/// 可复用的方形勾选行。
class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.value,
    required this.text,
    required this.onChanged,
    this.enabled = true,
  });

  final bool value;
  final String text;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Pressable(
      onTap: enabled ? () => onChanged(!value) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Checkbox(
            value: value,
            onChanged: enabled ? (next) => onChanged(next ?? false) : null,
            activeColor: c.blue,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          const SizedBox(width: Gap.sm),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(
                text,
                style: AppText.bodySm.copyWith(color: c.inkSoft, height: 1.55),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
