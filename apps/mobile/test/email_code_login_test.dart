/// 邮箱验证码校验、发送状态、倒计时与登录门禁测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/core/router.dart';
import 'package:xuewei_mobile/core/theme/app_theme.dart';
import 'package:xuewei_mobile/data/remote/api_client.dart';
import 'package:xuewei_mobile/domain/auth.dart';
import 'package:xuewei_mobile/domain/legal.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/domain/repositories.dart';
import 'package:xuewei_mobile/features/auth/email_code_login.dart';
import 'package:xuewei_mobile/features/auth/login_page.dart';

/// 可配置发送结果并记录登录参数的内存认证仓库。
class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository({this.sendResult = _sent});

  static const EmailCodeSentResult _sent = EmailCodeSentResult(
    sent: true,
    expireMinutes: 5,
    resendAfter: 60,
  );
  static const User user = User(
    id: 'u-code',
    email: 'student@edu.cn',
    nickname: '同学',
  );

  EmailCodeSentResult sendResult;
  Object? sendError;
  Object? signInError;
  int sendCalls = 0;
  int codeSignInCalls = 0;
  String? sentEmail;
  String? signedInEmail;
  String? signedInCode;

  @override
  Future<EmailCodeSentResult> sendEmailCode({required String email}) async {
    sendCalls++;
    sentEmail = email;
    final error = sendError;
    if (error != null) throw error;
    return sendResult;
  }

  @override
  Future<User> signInWithCode({
    required String email,
    required String code,
    String? deviceName,
  }) async {
    codeSignInCalls++;
    signedInEmail = email;
    signedInCode = code;
    final error = signInError;
    if (error != null) throw error;
    return user;
  }

  @override
  Future<User> signIn({
    required String email,
    required String password,
  }) async => user;

  @override
  Future<RegistrationStatus> registrationStatus() async =>
      const RegistrationStatus(enabled: true, mode: RegistrationMode.open);

  @override
  Future<User> signUp({
    required String email,
    required String password,
    String? displayName,
    String? deviceName,
  }) async => user;

  @override
  Future<bool> hasSession() async => false;

  @override
  Future<void> signOut() async {}

  @override
  Future<User?> currentUser() async => user;

  @override
  Future<User> updatePreferences({
    bool? dailyBriefing,
    bool? nightMute,
    bool? autoRecord,
  }) async => user;

  @override
  Future<LearningMemory> getLearningMemory() async => LearningMemory.empty;

  @override
  Future<LearningMemory> saveLearningMemory(LearningMemory memory) async =>
      memory;

  @override
  Future<String> exportAccountData() async => '';

  @override
  Future<void> deletePermanently({
    required String password,
    required String confirmation,
  }) async {}
}

/// 始终要求确认协议，用于验证验证码登录没有绕过法律门禁。
class _NeedsConsentLegalRepository implements LegalRepository {
  static const LegalStatus needsAcceptance = LegalStatus(
    requiredVersions: <String, String>{
      'terms': 'terms-v1',
      'privacy': 'privacy-v1',
    },
    accepted: <String, bool>{'terms': false, 'privacy': false},
    needsAcceptance: true,
    latestAgeGroup: 'adult',
  );

  @override
  Future<LegalStatus> status() async => needsAcceptance;

  @override
  Future<LegalDocument> document(LegalDocumentType type) async => LegalDocument(
    documentType: type.apiValue,
    title: type.displayName,
    version: 'v1',
  );

  @override
  Future<LegalStatus> accept({
    required String termsVersion,
    required String privacyVersion,
    required String ageGroup,
    required bool guardianConfirmed,
  }) async => needsAcceptance;
}

void main() {
  test('邮箱、六位验证码、倒计时与限流秒数解析', () {
    expect(EmailCodeLoginValidation.email(null), '请输入邮箱');
    expect(EmailCodeLoginValidation.email('bad-email'), '请输入有效的邮箱地址');
    expect(EmailCodeLoginValidation.email('student@edu.cn'), isNull);
    expect(EmailCodeLoginValidation.code(''), '请输入验证码');
    expect(EmailCodeLoginValidation.code('12a456'), '验证码为 6 位数字');
    expect(EmailCodeLoginValidation.code('123456'), isNull);
    expect(EmailCodeLoginValidation.decrementCountdown(60), 59);
    expect(EmailCodeLoginValidation.decrementCountdown(0), 0);
    expect(
      EmailCodeLoginValidation.retryAfterSeconds(
        const ApiException(
          code: 'RATE_LIMITED',
          message: '操作频繁',
          details: <String, dynamic>{'resend_after': 30},
        ),
      ),
      30,
    );
    expect(
      EmailCodeLoginValidation.retryAfterSeconds(
        const ApiException(code: 'RATE_LIMITED', message: '请 18 秒后重试'),
      ),
      18,
    );
    expect(
      EmailCodeLoginValidation.retryAfterSeconds(
        const ApiException(
          code: 'TOKEN_INVALID_OR_EXPIRED',
          message: '请 18 秒后重试',
        ),
      ),
      isNull,
    );
  });

  testWidgets('发送成功显示提示并倒计时，切换方式保留邮箱', (tester) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = _FakeAuthRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: const MaterialApp(
          home: LoginPage(initialEmail: ' Student@EDU.cn '),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('login-code-mode')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('email-code-input')), findsOneWidget);

    await tester.tap(find.byKey(const Key('email-code-send')));
    await tester.pumpAndSettle();
    expect(auth.sendCalls, 1);
    expect(auth.sentEmail, 'student@edu.cn');
    expect(find.textContaining('验证码已发送'), findsOneWidget);
    final sendButton = tester.widget<TextButton>(
      find.byKey(const Key('email-code-send')),
    );
    expect(sendButton.onPressed, isNull);
    expect(find.textContaining('秒后重发'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('58 秒后重发'), findsOneWidget);

    await tester.tap(find.byKey(const Key('email-code-back-password')));
    await tester.pumpAndSettle();
    final passwordEmail = tester.widget<TextField>(
      find.byKey(const Key('login-email')),
    );
    expect(passwordEmail.controller?.text, 'student@edu.cn');
  });

  testWidgets('sent=false 不谎报已发信，仅非空调试码可展示', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = _FakeAuthRepository(
      sendResult: const EmailCodeSentResult(
        sent: false,
        expireMinutes: 5,
        resendAfter: 60,
        debugCode: '123456',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: const MaterialApp(home: LoginPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login-code-mode')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('email-code-email')),
      'dev@edu.cn',
    );
    await tester.tap(find.byKey(const Key('email-code-send')));
    await tester.pumpAndSettle();

    expect(find.textContaining('未实际发信'), findsOneWidget);
    expect(find.byKey(const Key('email-code-debug')), findsOneWidget);
    expect(find.textContaining('验证码已发送'), findsNothing);
  });

  testWidgets('空表单不发请求，验证码登录成功后进入协议门禁', (tester) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = _FakeAuthRepository();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        legalRepositoryProvider.overrideWithValue(
          _NeedsConsentLegalRepository(),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const <Locale>[Locale('zh', 'CN')],
          routerConfig: container.read(routerProvider),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login-code-mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('email-code-submit')));
    await tester.pump();
    expect(find.text('请输入邮箱'), findsOneWidget);
    expect(find.text('请输入验证码'), findsOneWidget);
    expect(auth.codeSignInCalls, 0);

    await tester.enterText(
      find.byKey(const Key('email-code-email')),
      ' Student@EDU.cn ',
    );
    await tester.enterText(find.byKey(const Key('email-code-input')), '123456');
    await tester.tap(find.byKey(const Key('email-code-submit')));
    await tester.pumpAndSettle();

    expect(auth.codeSignInCalls, 1);
    expect(auth.signedInEmail, 'student@edu.cn');
    expect(auth.signedInCode, '123456');
    expect(
      container.read(routerProvider).state.matchedLocation,
      '/legal/consent',
    );
    expect(find.textContaining('协议'), findsWidgets);
  });
}
