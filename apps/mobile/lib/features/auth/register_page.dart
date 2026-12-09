/// 学委 · 邮箱自助注册
///
/// 是否开放由后端公开状态决定；注册成功只代表账号已创建，不代表邮箱已验证。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../data/remote/api_client.dart';
import '../../domain/auth.dart';
import 'auth_widgets.dart';
import 'registration_validation.dart';

/// 注册页；邀请制或状态加载失败时不展示可提交表单。
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _displayName = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirmPassword = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmation = true;
  bool _loading = false;

  /// 保留原始异常以识别稳定错误码，展示时再转换为中文文案。
  Object? _error;

  @override
  void dispose() {
    _email.dispose();
    _displayName.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  /// 校验并提交注册；成功后进入登录态与既有协议门禁流程。
  Future<void> _submit() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .signUp(
            email: _email.text.trim(),
            password: _password.text,
            displayName: _displayName.text.trim(),
          );
      if (!mounted) return;
      ref.read(legalGateProvider.notifier).reset();
      ref.read(authStateProvider.notifier).setSignedIn(true);
      ref.invalidate(currentUserProvider);
      context.go('/assistant');
    } on Object catch (error) {
      if (!mounted) return;
      if (apiErrorCode(error) == 'REGISTRATION_DISABLED') {
        ref.invalidate(registrationStatusProvider);
      }
      setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 重复邮箱时回到登录，并保留已输入的邮箱。
  void _goToLogin() {
    final email = Uri.encodeQueryComponent(_email.text.trim());
    context.go(email.isEmpty ? '/login' : '/login?email=$email');
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final status = ref.watch(registrationStatusProvider);

    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(horizontal: Gap.xxl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SizedBox(height: Gap.xl),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: CircleIconButton(
                      key: const Key('register-back'),
                      icon: AppIcons.arrowLeft,
                      semanticLabel: '返回登录',
                      onTap: _loading ? null : _goToLogin,
                    ),
                  ),
                  const SizedBox(height: Gap.lg),
                  const AuthBrandHero(),
                  const SizedBox(height: Gap.xxxl),
                  Text('创建账号', style: AppText.display.copyWith(color: c.ink)),
                  const SizedBox(height: Gap.xs),
                  Text(
                    status.value?.canRegister == true
                        ? '用邮箱开始使用学委，无需邮箱验证码。'
                        : '确认当前是否开放自助注册。',
                    style: AppText.bodySm.copyWith(color: c.pencil),
                  ),
                  const SizedBox(height: Gap.xxl),
                  _buildStatusBody(context, status),
                  const SizedBox(height: Gap.xl),
                  Center(
                    child: TextButton(
                      key: const Key('register-existing-login'),
                      onPressed: _loading ? null : _goToLogin,
                      child: const Text('已有账号？返回登录'),
                    ),
                  ),
                  const SizedBox(height: Gap.lg),
                  const AuthLegalNotice(prefix: '注册及登录后需阅读并同意'),
                  const SizedBox(height: Gap.xxxl),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 加载、失败、邀请制和开放表单四种状态互斥展示。
  Widget _buildStatusBody(
    BuildContext context,
    AsyncValue<RegistrationStatus> status,
  ) {
    if (status.isLoading && !status.hasValue) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: Gap.huge),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (status.hasError) {
      return _RegistrationMessage(
        icon: AppIcons.circleAlert,
        title: '暂时无法确认注册状态',
        description: '网络或服务可能暂时不可用。请重试，已有账号仍可返回登录。',
        actionLabel: '重新检查',
        onAction: () => ref.invalidate(registrationStatusProvider),
      );
    }

    final registration = status.value;
    if (registration == null || !registration.canRegister) {
      return _RegistrationMessage(
        icon: AppIcons.mail,
        title: '当前为邀请制',
        description: '暂未开放邮箱自助注册，请联系管理员获取账号；已有账号可直接登录。',
        actionLabel: '返回登录',
        onAction: _goToLogin,
      );
    }

    return _buildForm(context);
  }

  /// 开放注册表单；所有字段均可通过 Key 在测试中定位。
  Widget _buildForm(BuildContext context) {
    final c = XueweiColors.of(context);

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _FieldLabel('邮箱', optional: false),
          const SizedBox(height: Gap.sm),
          TextFormField(
            key: const Key('register-email'),
            controller: _email,
            enabled: !_loading,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const <String>[AutofillHints.email],
            validator: RegistrationValidation.email,
            decoration: const InputDecoration(
              hintText: 'name@edu.cn',
              prefixIcon: Padding(
                padding: EdgeInsets.only(left: Gap.lg, right: Gap.sm),
                child: LineIcon(AppIcons.mail, size: IconSize.md),
              ),
              prefixIconConstraints: BoxConstraints(minWidth: 0),
            ),
          ),
          const SizedBox(height: Gap.lg),
          _FieldLabel('昵称', optional: true),
          const SizedBox(height: Gap.sm),
          TextFormField(
            key: const Key('register-display-name'),
            controller: _displayName,
            enabled: !_loading,
            textInputAction: TextInputAction.next,
            maxLength: 80,
            validator: RegistrationValidation.displayName,
            decoration: const InputDecoration(
              hintText: '怎么称呼你（可不填）',
              counterText: '',
              prefixIcon: Padding(
                padding: EdgeInsets.only(left: Gap.lg, right: Gap.sm),
                child: LineIcon(AppIcons.profile, size: IconSize.md),
              ),
              prefixIconConstraints: BoxConstraints(minWidth: 0),
            ),
          ),
          const SizedBox(height: Gap.lg),
          _FieldLabel('密码', optional: false),
          const SizedBox(height: Gap.sm),
          TextFormField(
            key: const Key('register-password'),
            controller: _password,
            enabled: !_loading,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.next,
            autofillHints: const <String>[AutofillHints.newPassword],
            validator: RegistrationValidation.password,
            decoration: InputDecoration(
              hintText: '至少 8 位，含字母和数字',
              prefixIcon: const Padding(
                padding: EdgeInsets.only(left: Gap.lg, right: Gap.sm),
                child: LineIcon(AppIcons.shield, size: IconSize.md),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 0),
              suffixIcon: _VisibilityButton(
                key: const Key('register-toggle-password'),
                visible: !_obscurePassword,
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
          ),
          const SizedBox(height: Gap.lg),
          _FieldLabel('确认密码', optional: false),
          const SizedBox(height: Gap.sm),
          TextFormField(
            key: const Key('register-confirm-password'),
            controller: _confirmPassword,
            enabled: !_loading,
            obscureText: _obscureConfirmation,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            validator: (value) => RegistrationValidation.confirmPassword(
              _password.text,
              value ?? '',
            ),
            decoration: InputDecoration(
              hintText: '再次输入密码',
              prefixIcon: const Padding(
                padding: EdgeInsets.only(left: Gap.lg, right: Gap.sm),
                child: LineIcon(AppIcons.shield, size: IconSize.md),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 0),
              suffixIcon: _VisibilityButton(
                key: const Key('register-toggle-confirmation'),
                visible: !_obscureConfirmation,
                onPressed: () => setState(
                  () => _obscureConfirmation = !_obscureConfirmation,
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.sm),
          Text(
            '密码至少 8 位，需同时包含字母和数字。当前不验证邮箱所有权。',
            style: AppText.caption.copyWith(color: c.pencilFaint),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: Gap.md),
            _RegistrationError(
              message: apiErrorMessage(_error!),
              duplicateEmail: apiErrorCode(_error!) == 'EMAIL_ALREADY_EXISTS',
              onLogin: _goToLogin,
            ),
          ],
          const SizedBox(height: Gap.xxl),
          PrimaryButton(
            key: const Key('register-submit'),
            label: '注册并登录',
            loading: _loading,
            trailingIcon: AppIcons.arrowRight,
            onTap: _submit,
          ),
        ],
      ),
    );
  }
}

/// 字段标题，可选字段以弱化文字标注。
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label, {required this.optional});

  final String label;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Row(
      children: <Widget>[
        Text(label, style: AppText.caption.copyWith(color: c.pencil)),
        if (optional) ...<Widget>[
          const SizedBox(width: Gap.xs),
          Text('（选填）', style: AppText.caption.copyWith(color: c.pencilFaint)),
        ],
      ],
    );
  }
}

/// 密码可见性切换；图标明确表达当前动作对应的状态。
class _VisibilityButton extends StatelessWidget {
  const _VisibilityButton({
    super.key,
    required this.visible,
    required this.onPressed,
  });

  final bool visible;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return IconButton(
      onPressed: onPressed,
      tooltip: visible ? '隐藏密码' : '显示密码',
      icon: LineIcon(
        visible ? AppIcons.eyeOff : AppIcons.eye,
        size: IconSize.md,
        color: c.pencil,
      ),
    );
  }
}

/// 后端注册错误；重复邮箱时额外提供返回登录的明确操作。
class _RegistrationError extends StatelessWidget {
  const _RegistrationError({
    required this.message,
    required this.duplicateEmail,
    required this.onLogin,
  });

  final String message;
  final bool duplicateEmail;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Container(
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(
        color: c.redWash,
        borderRadius: Radii.controlBr,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              LineIcon(AppIcons.circleAlert, size: IconSize.sm, color: c.red),
              const SizedBox(width: Gap.sm),
              Expanded(
                child: Text(
                  message,
                  style: AppText.caption.copyWith(color: c.red),
                ),
              ),
            ],
          ),
          if (duplicateEmail)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('register-duplicate-login'),
                onPressed: onLogin,
                child: const Text('使用该邮箱登录'),
              ),
            ),
        ],
      ),
    );
  }
}

/// 邀请制、状态失败等非表单说明。
class _RegistrationMessage extends StatelessWidget {
  const _RegistrationMessage({
    required this.icon,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String description;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Gap.xxl),
      decoration: BoxDecoration(
        color: c.paperElevated,
        borderRadius: Radii.cardBr,
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        children: <Widget>[
          LineIcon(icon, size: IconSize.xl, color: c.blue),
          const SizedBox(height: Gap.lg),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppText.headline.copyWith(color: c.ink),
          ),
          const SizedBox(height: Gap.sm),
          Text(
            description,
            textAlign: TextAlign.center,
            style: AppText.bodySm.copyWith(color: c.pencil, height: 1.7),
          ),
          const SizedBox(height: Gap.lg),
          SecondaryButton(label: actionLabel, expand: false, onTap: onAction),
        ],
      ),
    );
  }
}
