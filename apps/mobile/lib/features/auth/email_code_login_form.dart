/// 学委 · 邮箱验证码登录表单
///
/// 发送状态以服务端 sent 为准，调试码只在非 Release 包且非空时展示。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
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
import 'email_code_login.dart';

/// 验证码表单；邮箱状态由登录页与密码表单共享。
class EmailCodeLoginForm extends ConsumerStatefulWidget {
  const EmailCodeLoginForm({
    super.key,
    required this.emailController,
    required this.registration,
    required this.onUsePassword,
  });

  /// 与密码表单共用邮箱控制器，切换登录方式时保留输入。
  final TextEditingController emailController;
  final RegistrationStatus? registration;
  final VoidCallback onUsePassword;

  @override
  ConsumerState<EmailCodeLoginForm> createState() => _EmailCodeLoginFormState();
}

class _EmailCodeLoginFormState extends ConsumerState<EmailCodeLoginForm> {
  final TextEditingController _code = TextEditingController();
  Timer? _resendTimer;

  bool _sending = false;
  bool _submitting = false;
  int _resendSeconds = 0;
  String? _emailError;
  String? _codeError;
  String? _error;
  String? _errorCode;
  EmailCodeSentResult? _sentResult;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _code.dispose();
    super.dispose();
  }

  /// 开始重发倒计时；同一时刻只保留一个周期定时器。
  void _startCountdown(int seconds) {
    _resendTimer?.cancel();
    if (!mounted) return;
    setState(() => _resendSeconds = seconds);
    if (seconds <= 0) return;

    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final next = EmailCodeLoginValidation.decrementCountdown(_resendSeconds);
      setState(() => _resendSeconds = next);
      if (next == 0) timer.cancel();
    });
  }

  /// 更换邮箱后，旧邮箱的发送结果和倒计时都不再适用。
  void _changeEmail() {
    _resendTimer?.cancel();
    setState(() {
      _emailError = null;
      _sentResult = null;
      _resendSeconds = 0;
      _error = null;
      _errorCode = null;
    });
  }

  /// 发送验证码前只校验邮箱；429 若给出等待时间则同步倒计时。
  Future<void> _sendCode() async {
    if (_sending || _resendSeconds > 0) return;
    final emailError = EmailCodeLoginValidation.email(
      widget.emailController.text,
    );
    setState(() => _emailError = emailError);
    if (emailError != null) return;

    final email = widget.emailController.text.trim().toLowerCase();
    widget.emailController.text = email;
    setState(() {
      _sending = true;
      _error = null;
      _errorCode = null;
      _sentResult = null;
    });

    try {
      final result = await ref
          .read(authRepositoryProvider)
          .sendEmailCode(email: email);
      if (!mounted) return;
      setState(() => _sentResult = result);
      _startCountdown(result.resendAfter > 0 ? result.resendAfter : 60);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(error);
        _errorCode = apiErrorCode(error);
      });
      final retryAfter = EmailCodeLoginValidation.retryAfterSeconds(error);
      if (retryAfter != null) _startCountdown(retryAfter);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// 提交六位验证码；成功后与密码登录一样重置协议门禁。
  Future<void> _submit() async {
    if (_submitting) return;
    final emailError = EmailCodeLoginValidation.email(
      widget.emailController.text,
    );
    final codeError = EmailCodeLoginValidation.code(_code.text);
    setState(() {
      _emailError = emailError;
      _codeError = codeError;
      _error = null;
      _errorCode = null;
    });
    if (emailError != null || codeError != null) return;

    final email = widget.emailController.text.trim().toLowerCase();
    final code = _code.text.trim();
    widget.emailController.text = email;
    setState(() => _submitting = true);

    try {
      await ref
          .read(authRepositoryProvider)
          .signInWithCode(email: email, code: code);
      if (!mounted) return;
      ref.read(legalGateProvider.notifier).reset();
      ref.read(authStateProvider.notifier).setSignedIn(true);
      ref.invalidate(currentUserProvider);
      context.go('/assistant');
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = apiErrorMessage(error);
        _errorCode = apiErrorCode(error);
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final result = _sentResult;
    final debugCode = result?.debugCode;
    final showDebugCode =
        kDebugMode && debugCode != null && debugCode.isNotEmpty;
    final registrationClosed = _errorCode == 'REGISTRATION_DISABLED';
    final accountDisabled = _errorCode == 'ACCOUNT_DISABLED';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('邮箱', style: AppText.caption.copyWith(color: c.pencil)),
        const SizedBox(height: Gap.sm),
        TextField(
          key: const Key('email-code-email'),
          controller: widget.emailController,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          onChanged: (_) => _changeEmail(),
          style: AppText.body.copyWith(color: c.ink),
          decoration: InputDecoration(
            hintText: 'name@edu.cn',
            errorText: _emailError,
            prefixIcon: const Padding(
              padding: EdgeInsets.only(left: Gap.lg, right: Gap.sm),
              child: LineIcon(AppIcons.mail, size: IconSize.md),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 0),
          ),
        ),
        const SizedBox(height: Gap.lg),
        Text('验证码', style: AppText.caption.copyWith(color: c.pencil)),
        const SizedBox(height: Gap.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const Key('email-code-input'),
                controller: _code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                onChanged: (value) {
                  final digits = value.replaceAll(RegExp(r'\D'), '');
                  if (digits != value) {
                    _code.value = TextEditingValue(
                      text: digits,
                      selection: TextSelection.collapsed(offset: digits.length),
                    );
                  }
                  setState(() {
                    _codeError = null;
                    _error = null;
                    _errorCode = null;
                  });
                },
                style: AppText.body.copyWith(color: c.ink),
                decoration: InputDecoration(
                  hintText: '6 位数字',
                  errorText: _codeError,
                  counterText: '',
                  prefixIcon: const Padding(
                    padding: EdgeInsets.only(left: Gap.lg, right: Gap.sm),
                    child: LineIcon(AppIcons.shield, size: IconSize.md),
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 0),
                ),
              ),
            ),
            const SizedBox(width: Gap.md),
            SizedBox(
              height: 48,
              child: TextButton(
                key: const Key('email-code-send'),
                onPressed: _sending || _resendSeconds > 0 ? null : _sendCode,
                child: Text(
                  _sending
                      ? '发送中…'
                      : _resendSeconds > 0
                      ? '$_resendSeconds 秒后重发'
                      : '发送验证码',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Gap.xs),
        Text(
          '验证码 5 分钟内有效，只能使用一次。',
          style: AppText.caption.copyWith(color: c.pencilFaint),
        ),
        if (result != null && result.sent) ...<Widget>[
          const SizedBox(height: Gap.md),
          _CodeMessage(
            message:
                '验证码已发送${result.expireMinutes > 0 ? '，${result.expireMinutes} 分钟内有效' : ''}。'
                '没有收到时请检查垃圾邮件或稍后重发。',
            color: c.green,
          ),
        ],
        if (result != null && !result.sent) ...<Widget>[
          const SizedBox(height: Gap.md),
          _CodeMessage(
            message: showDebugCode
                ? '当前开发环境未实际发信，可直接使用下方开发验证码。'
                : '当前环境未实际发信，请改用密码登录或联系管理员。',
            color: c.pencil,
          ),
        ],
        if (showDebugCode) ...<Widget>[
          const SizedBox(height: Gap.sm),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(Gap.md),
            decoration: BoxDecoration(
              color: c.amberWash,
              borderRadius: Radii.controlBr,
            ),
            child: Text(
              '开发环境验证码：$debugCode',
              key: const Key('email-code-debug'),
              style: AppText.caption.copyWith(
                color: c.ink,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.5,
              ),
            ),
          ),
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: Gap.md),
          _CodeMessage(message: _error!, color: c.red),
          if (registrationClosed || accountDisabled) ...<Widget>[
            const SizedBox(height: Gap.xs),
            Text(
              registrationClosed
                  ? '该邮箱可能尚未注册，或当前已关闭自助注册。'
                  : '管理员停用的账号无法自行恢复，请联系管理员。',
              style: AppText.caption.copyWith(color: c.pencil),
            ),
            if (registrationClosed)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('email-code-registration'),
                  onPressed: () => context.go('/register'),
                  child: Text(
                    widget.registration?.canRegister == true
                        ? '前往注册'
                        : '查看注册与开通说明',
                  ),
                ),
              ),
          ],
        ],
        const SizedBox(height: Gap.xl),
        PrimaryButton(
          key: const Key('email-code-submit'),
          label: '验证码登录',
          loading: _submitting,
          trailingIcon: AppIcons.arrowRight,
          onTap: _submit,
        ),
        const SizedBox(height: Gap.sm),
        Center(
          child: TextButton(
            key: const Key('email-code-back-password'),
            onPressed: widget.onUsePassword,
            child: const Text('返回密码登录'),
          ),
        ),
      ],
    );
  }
}

/// 验证码发送状态和错误信息。
class _CodeMessage extends StatelessWidget {
  const _CodeMessage({required this.message, required this.color});

  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: LineIcon(
            AppIcons.circleAlert,
            size: IconSize.sm,
            color: color,
          ),
        ),
        const SizedBox(width: Gap.sm),
        Expanded(
          child: Text(
            message,
            style: AppText.caption.copyWith(color: color, height: 1.5),
          ),
        ),
      ],
    );
  }
}
