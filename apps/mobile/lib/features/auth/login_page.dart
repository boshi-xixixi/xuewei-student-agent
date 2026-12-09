/// 学委 · 登录
///
/// 邮箱 + 自设密码；注册入口由后端公开状态决定，失败不阻塞登录。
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
import 'email_code_login_form.dart';

/// 登录页
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.initialEmail});

  /// 从注册页返回或重复邮箱时保留的邮箱。
  final String? initialEmail;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  late final TextEditingController _email = TextEditingController(
    text: widget.initialEmail ?? const String.fromEnvironment('LOGIN_EMAIL'),
  );
  final TextEditingController _password = TextEditingController(
    text: const String.fromEnvironment('LOGIN_PASSWORD'),
  );

  @override
  void didUpdateWidget(covariant LoginPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 同一路由实例仅查询参数变化时，也能带入注册页返回的邮箱。
    final email = widget.initialEmail;
    if (email != null &&
        email != oldWidget.initialEmail &&
        email != _email.text) {
      _email.text = email;
    }
  }

  bool _obscure = true;
  bool _loading = false;
  bool _codeMode = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// 登录成功后先重置协议门禁，再更新登录态并进入既有路由流程。
  Future<void> _submit() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref
          .read(authRepositoryProvider)
          .signIn(email: _email.text, password: _password.text);
      if (!mounted) return;
      ref.read(legalGateProvider.notifier).reset();
      ref.read(authStateProvider.notifier).setSignedIn(true);
      ref.invalidate(currentUserProvider);
      context.go('/assistant');
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = apiErrorMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final registrationStatus = ref.watch(registrationStatusProvider);

    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: Gap.xxl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SizedBox(height: Gap.xxxl),
                  const AuthBrandHero(),
                  const SizedBox(height: Gap.xxxl),
                  Text('登录', style: AppText.display.copyWith(color: c.ink)),
                  const SizedBox(height: Gap.xs),
                  Text(
                    _codeMode ? '使用邮箱验证码登录' : '使用学校邮箱登录',
                    style: AppText.bodySm.copyWith(color: c.pencil),
                  ),
                  const SizedBox(height: Gap.lg),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextButton(
                          key: const Key('login-password-mode'),
                          onPressed: _codeMode
                              ? () => setState(() {
                                  _codeMode = false;
                                  _error = null;
                                })
                              : null,
                          child: Text(
                            '密码登录',
                            style: AppText.bodySm.copyWith(
                              color: !_codeMode ? c.blue : c.pencil,
                              fontWeight: !_codeMode
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextButton(
                          key: const Key('login-code-mode'),
                          onPressed: !_codeMode
                              ? () => setState(() {
                                  _codeMode = true;
                                  _error = null;
                                })
                              : null,
                          child: Text(
                            '验证码登录',
                            style: AppText.bodySm.copyWith(
                              color: _codeMode ? c.blue : c.pencil,
                              fontWeight: _codeMode
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Gap.lg),
                  if (_codeMode)
                    EmailCodeLoginForm(
                      emailController: _email,
                      registration: registrationStatus.value,
                      onUsePassword: () => setState(() => _codeMode = false),
                    )
                  else ...<Widget>[
                    Text(
                      '邮箱',
                      style: AppText.caption.copyWith(color: c.pencil),
                    ),
                    const SizedBox(height: Gap.sm),
                    TextField(
                      key: const Key('login-email'),
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      style: AppText.body.copyWith(color: c.ink),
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
                    Text(
                      '密码',
                      style: AppText.caption.copyWith(color: c.pencil),
                    ),
                    const SizedBox(height: Gap.sm),
                    TextField(
                      key: const Key('login-password'),
                      controller: _password,
                      obscureText: _obscure,
                      style: AppText.body.copyWith(color: c.ink),
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        hintText: '你的密码',
                        prefixIcon: const Padding(
                          padding: EdgeInsets.only(left: Gap.lg, right: Gap.sm),
                          child: LineIcon(AppIcons.shield, size: IconSize.md),
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 0,
                        ),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: LineIcon(
                            AppIcons.eye,
                            size: IconSize.md,
                            color: c.pencil,
                          ),
                        ),
                      ),
                    ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: Gap.md),
                      _LoginError(message: _error!),
                    ],
                    const SizedBox(height: Gap.xxl),
                    PrimaryButton(
                      key: const Key('login-submit'),
                      label: '登录',
                      loading: _loading,
                      trailingIcon: AppIcons.arrowRight,
                      onTap: _submit,
                    ),
                  ],
                  const SizedBox(height: Gap.md),
                  _RegistrationEntry(status: registrationStatus),
                  const SizedBox(height: Gap.lg),
                  const AuthLegalNotice(),
                  const SizedBox(height: Gap.md),
                  Center(
                    child: Text(
                      '有我帮你记着，放心学。',
                      style: AppText.caption.copyWith(color: c.pencilFaint),
                    ),
                  ),
                  const SizedBox(height: Gap.xxxl),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 登录错误提示条。
class _LoginError extends StatelessWidget {
  const _LoginError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Container(
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(
        color: c.redWash,
        borderRadius: Radii.controlBr,
      ),
      child: Row(
        children: <Widget>[
          LineIcon(AppIcons.circleAlert, size: IconSize.sm, color: c.red),
          const SizedBox(width: Gap.sm),
          Expanded(
            child: Text(message, style: AppText.caption.copyWith(color: c.red)),
          ),
        ],
      ),
    );
  }
}

/// 根据公开注册状态展示创建账号、邀请制说明或可重试的加载错误。
class _RegistrationEntry extends ConsumerWidget {
  const _RegistrationEntry({required this.status});

  final AsyncValue<RegistrationStatus> status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);

    if (status.hasError) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text('注册状态暂不可用', style: AppText.caption.copyWith(color: c.pencil)),
          TextButton(
            onPressed: () => ref.invalidate(registrationStatusProvider),
            child: const Text('重试'),
          ),
        ],
      );
    }

    final registration = status.value;
    if (registration == null) {
      return Center(
        child: Text(
          '正在确认注册方式…',
          style: AppText.caption.copyWith(color: c.pencilFaint),
        ),
      );
    }

    if (!registration.canRegister) {
      return Center(
        child: Text(
          '当前为邀请制，账号由管理员发放。',
          textAlign: TextAlign.center,
          style: AppText.caption.copyWith(color: c.pencil),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text('还没有账号？', style: AppText.caption.copyWith(color: c.pencil)),
        TextButton(
          key: const Key('login-create-account'),
          onPressed: () => context.go('/register'),
          child: const Text('创建账号'),
        ),
      ],
    );
  }
}
