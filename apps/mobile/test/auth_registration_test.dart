/// 邮箱注册状态、输入校验、页面交互与路由门禁测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/core/router.dart';
import 'package:xuewei_mobile/core/theme/app_theme.dart';
import 'package:xuewei_mobile/core/widgets/buttons.dart';
import 'package:xuewei_mobile/data/remote/api_client.dart';
import 'package:xuewei_mobile/domain/auth.dart';
import 'package:xuewei_mobile/domain/legal.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/domain/repositories.dart';
import 'package:xuewei_mobile/features/auth/login_page.dart';
import 'package:xuewei_mobile/features/auth/register_page.dart';
import 'package:xuewei_mobile/features/auth/registration_validation.dart';

/// 可配置注册状态和注册结果的内存认证仓库。
class _FakeAuthRepository implements AuthRepository {
  _FakeAuthRepository({
    this.status = const RegistrationStatus(
      enabled: true,
      mode: RegistrationMode.open,
    ),
  });

  RegistrationStatus status;
  Object? statusError;
  Object? signUpError;
  int signUpCalls = 0;
  String? registeredEmail;
  String? registeredName;
  String? registeredPassword;

  static const User _user = User(
    id: 'u-test',
    email: 'student@edu.cn',
    nickname: '同学',
  );

  @override
  Future<RegistrationStatus> registrationStatus() async {
    final error = statusError;
    if (error != null) throw error;
    return status;
  }

  @override
  Future<User> signUp({
    required String email,
    required String password,
    String? displayName,
    String? deviceName,
  }) async {
    signUpCalls++;
    registeredEmail = email;
    registeredPassword = password;
    registeredName = displayName;
    final error = signUpError;
    if (error != null) throw error;
    return _user;
  }

  @override
  Future<User> signIn({required String email, required String password}) async {
    return _user;
  }

  @override
  Future<EmailCodeSentResult> sendEmailCode({required String email}) async {
    return const EmailCodeSentResult(
      sent: true,
      expireMinutes: 5,
      resendAfter: 60,
    );
  }

  @override
  Future<User> signInWithCode({
    required String email,
    required String code,
    String? deviceName,
  }) async => _user;

  @override
  Future<bool> hasSession() async => false;

  @override
  Future<void> signOut() async {}

  @override
  Future<User?> currentUser() async => _user;

  @override
  Future<User> updatePreferences({
    bool? dailyBriefing,
    bool? nightMute,
    bool? autoRecord,
  }) async => _user;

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

/// 始终要求确认协议的法律仓库，用于验证注册成功不绕过门禁。
class _NeedsConsentLegalRepository implements LegalRepository {
  int statusCalls = 0;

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
  Future<LegalStatus> status() async {
    statusCalls++;
    return needsAcceptance;
  }

  @override
  Future<LegalDocument> document(LegalDocumentType type) async {
    return LegalDocument(
      documentType: type.apiValue,
      title: type.displayName,
      version: 'v1',
    );
  }

  @override
  Future<LegalStatus> accept({
    required String termsVersion,
    required String privacyVersion,
    required String ageGroup,
    required bool guardianConfirmed,
  }) async => needsAcceptance;
}

/// 用独立 GoRouter 装载注册页，避免渲染主壳及无关业务 Provider。
Future<GoRouter> _pumpRegisterPage(
  WidgetTester tester, {
  required _FakeAuthRepository auth,
  LegalRepository? legal,
  String initialLocation = '/register',
  bool signedIn = false,
}) async {
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: <RouteBase>[
      GoRoute(
        path: '/login',
        builder: (context, state) =>
            LoginPage(initialEmail: state.uri.queryParameters['email']),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterPage(),
      ),
      GoRoute(
        path: '/legal/consent',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('协议确认页'))),
      ),
      GoRoute(
        path: '/assistant',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('助手首页'))),
      ),
    ],
    redirect: (context, state) {
      final atAuth =
          state.matchedLocation == '/login' ||
          state.matchedLocation == '/register';
      if (!signedIn && !atAuth) return '/login';
      if (signedIn && atAuth) return '/assistant';
      return null;
    },
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        if (legal != null) legalRepositoryProvider.overrideWithValue(legal),
      ],
      child: MaterialApp.router(
        theme: AppTheme.light,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const <Locale>[Locale('zh', 'CN')],
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  test('注册状态解析开放、邀请制和异常缺省值', () {
    final open = RegistrationStatus.fromJson(<String, dynamic>{
      'enabled': true,
      'mode': 'open',
    });
    expect(open.canRegister, isTrue);
    expect(open.mode, RegistrationMode.open);

    final inviteOnly = RegistrationStatus.fromJson(<String, dynamic>{
      'enabled': false,
      'mode': 'invite_only',
    });
    expect(inviteOnly.canRegister, isFalse);

    final inconsistent = RegistrationStatus.fromJson(<String, dynamic>{
      'enabled': true,
      'mode': 'invite_only',
    });
    expect(inconsistent.canRegister, isFalse);

    final malformed = RegistrationStatus.fromJson(<String, dynamic>{
      'enabled': true,
      'mode': 'unknown',
    });
    expect(malformed.canRegister, isFalse);
  });

  test('邮箱、密码和确认密码校验与后端规则一致', () {
    expect(RegistrationValidation.email(null), '请输入邮箱');
    expect(RegistrationValidation.email('student@edu.cn'), isNull);
    expect(RegistrationValidation.email('not-an-email'), '请输入有效的邮箱地址');

    expect(RegistrationValidation.password(null), '密码至少需要 8 位');
    expect(RegistrationValidation.password('abc123'), '密码至少需要 8 位');
    expect(RegistrationValidation.password('abcdefgh'), '密码需同时包含字母和数字');
    expect(RegistrationValidation.password('12345678'), '密码需同时包含字母和数字');
    expect(RegistrationValidation.password('study123'), isNull);

    expect(
      RegistrationValidation.confirmPassword('study123', 'study456'),
      '两次输入的密码不一致',
    );
    expect(
      RegistrationValidation.confirmPassword('study123', 'study123'),
      isNull,
    );
    expect(RegistrationValidation.displayName(null), isNull);
  });

  testWidgets('注册页渲染完整表单，空表单和弱密码不会发起请求', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = _FakeAuthRepository();
    await _pumpRegisterPage(tester, auth: auth);

    expect(find.text('创建账号'), findsOneWidget);
    expect(find.byKey(const Key('register-email')), findsOneWidget);
    expect(find.byKey(const Key('register-display-name')), findsOneWidget);
    expect(find.byKey(const Key('register-password')), findsOneWidget);
    expect(find.byKey(const Key('register-confirm-password')), findsOneWidget);
    expect(find.textContaining('当前不验证邮箱所有权'), findsOneWidget);

    await tester.tap(find.byKey(const Key('register-submit')));
    await tester.pump();
    expect(find.text('请输入邮箱'), findsOneWidget);
    expect(auth.signUpCalls, 0);

    await tester.enterText(
      find.byKey(const Key('register-email')),
      'student@edu.cn',
    );
    await tester.enterText(
      find.byKey(const Key('register-password')),
      'abcdefgh',
    );
    await tester.enterText(
      find.byKey(const Key('register-confirm-password')),
      'abcdefgh',
    );
    await tester.tap(find.byKey(const Key('register-submit')));
    await tester.pump();

    expect(find.text('密码需同时包含字母和数字'), findsOneWidget);
    expect(auth.signUpCalls, 0);

    final passwordField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('register-password')),
        matching: find.byType(TextField),
      ),
    );
    expect(passwordField.obscureText, isTrue);
    await tester.tap(find.byKey(const Key('register-toggle-password')));
    await tester.pump();
    final revealedField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('register-password')),
        matching: find.byType(TextField),
      ),
    );
    expect(revealedField.obscureText, isFalse);
  });

  testWidgets('邀请制隐藏表单，状态失败可重试且默认不开放', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = _FakeAuthRepository(
      status: const RegistrationStatus(
        enabled: false,
        mode: RegistrationMode.inviteOnly,
      ),
    );
    await _pumpRegisterPage(tester, auth: auth);
    expect(find.text('当前为邀请制'), findsOneWidget);
    expect(find.byKey(const Key('register-email')), findsNothing);

    auth.statusError = const ApiException(
      code: 'NETWORK_ERROR',
      message: '网络异常',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpRegisterPage(tester, auth: auth);
    expect(find.text('暂时无法确认注册状态'), findsOneWidget);
    expect(find.byKey(const Key('register-email')), findsNothing);

    auth.statusError = null;
    auth.status = const RegistrationStatus(
      enabled: true,
      mode: RegistrationMode.open,
    );
    await tester.tap(find.text('重新检查'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('register-email')), findsOneWidget);
  });

  testWidgets('重复邮箱显示后端错误并可带邮箱返回登录', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = _FakeAuthRepository()
      ..signUpError = const ApiException(
        code: 'EMAIL_ALREADY_EXISTS',
        message: '这个邮箱已被使用',
        statusCode: 409,
      );
    final router = await _pumpRegisterPage(tester, auth: auth);

    await tester.enterText(
      find.byKey(const Key('register-email')),
      ' duplicate@edu.cn ',
    );
    await tester.enterText(
      find.byKey(const Key('register-display-name')),
      ' 同学 ',
    );
    await tester.enterText(
      find.byKey(const Key('register-password')),
      'study123',
    );
    await tester.enterText(
      find.byKey(const Key('register-confirm-password')),
      'study123',
    );
    await tester.tap(find.byKey(const Key('register-submit')));
    await tester.pumpAndSettle();

    expect(auth.signUpCalls, 1);
    expect(auth.registeredEmail, 'duplicate@edu.cn');
    expect(auth.registeredName, '同学');
    expect(find.text('这个邮箱已被使用'), findsOneWidget);
    expect(find.byKey(const Key('register-duplicate-login')), findsOneWidget);

    await tester.tap(find.byKey(const Key('register-duplicate-login')));
    await tester.pumpAndSettle();
    expect(router.state.matchedLocation, '/login');
    expect(router.state.uri.queryParameters['email'], 'duplicate@edu.cn');
    final loginPage = tester.widget<LoginPage>(find.byType(LoginPage));
    expect(loginPage.initialEmail, 'duplicate@edu.cn');
    final loginEmail = tester.widget<TextField>(
      find.byKey(const Key('login-email')),
    );
    expect(loginEmail.controller?.text, 'duplicate@edu.cn');
  });

  testWidgets('注册成功更新登录态、重置协议门禁并进入协议确认', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = _FakeAuthRepository();
    final legal = _NeedsConsentLegalRepository();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        legalRepositoryProvider.overrideWithValue(legal),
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
    final router = container.read(routerProvider);
    router.go('/register');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('register-email')),
      'new@edu.cn',
    );
    await tester.enterText(
      find.byKey(const Key('register-password')),
      'study123',
    );
    await tester.enterText(
      find.byKey(const Key('register-confirm-password')),
      'study123',
    );
    await tester.tap(find.byKey(const Key('register-submit')));
    await tester.pumpAndSettle();

    expect(auth.signUpCalls, 1);
    expect(router.state.matchedLocation, '/legal/consent');
    expect(find.textContaining('协议'), findsWidgets);
    expect(legal.statusCalls, greaterThan(0));
  });

  testWidgets('320 像素窄屏且键盘弹起时仍可滚动到注册按钮', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await _pumpRegisterPage(tester, auth: _FakeAuthRepository());
    await tester.enterText(
      find.byKey(const Key('register-email')),
      'small@edu.cn',
    );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.byKey(const Key('register-submit')),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('register-submit')), findsOneWidget);
    final buttonRect = tester.getRect(find.byKey(const Key('register-submit')));
    expect(buttonRect.bottom, lessThanOrEqualTo(568 - 260));
  });

  testWidgets('登录页按注册状态显示入口，失败不阻塞登录且可重试', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = _FakeAuthRepository()
      ..statusError = const ApiException(
        code: 'NETWORK_ERROR',
        message: '网络异常',
      );
    await _pumpRegisterPage(tester, auth: auth, initialLocation: '/login');

    expect(find.text('注册状态暂不可用'), findsOneWidget);
    expect(find.byKey(const Key('login-create-account')), findsNothing);
    final loginButton = tester.widget<PrimaryButton>(
      find.byKey(const Key('login-submit')),
    );
    expect(loginButton.onTap, isNotNull);

    auth.statusError = null;
    auth.status = const RegistrationStatus(
      enabled: false,
      mode: RegistrationMode.inviteOnly,
    );
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('当前为邀请制，账号由管理员发放。'), findsOneWidget);
    expect(find.byKey(const Key('login-create-account')), findsNothing);

    auth.status = const RegistrationStatus(
      enabled: true,
      mode: RegistrationMode.open,
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LoginPage)),
    );
    container.invalidate(registrationStatusProvider);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login-create-account')), findsOneWidget);

    await tester.tap(find.byKey(const Key('login-create-account')));
    await tester.pumpAndSettle();
    expect(find.byType(RegisterPage), findsOneWidget);
  });

  testWidgets('正式路由放行注册页，已登录访问会跳离认证页', (tester) async {
    final auth = _FakeAuthRepository();
    final legal = _NeedsConsentLegalRepository();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        legalRepositoryProvider.overrideWithValue(legal),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.light,
          routerConfig: container.read(routerProvider),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);

    container.read(routerProvider).go('/register');
    await tester.pumpAndSettle();
    expect(find.byType(RegisterPage), findsOneWidget);

    container.read(authStateProvider.notifier).setSignedIn(true);
    await tester.pumpAndSettle();
    expect(find.byType(RegisterPage), findsNothing);
    expect(
      container.read(routerProvider).state.matchedLocation,
      '/legal/consent',
    );
  });
}
