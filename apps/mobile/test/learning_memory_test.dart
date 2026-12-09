/// 学习记忆模型与管理页交互测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/domain/auth.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/domain/repositories.dart';
import 'package:xuewei_mobile/features/profile/learning_memory_page.dart';

/// 内存认证仓库，只记录学习记忆读写，不发起网络请求。
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository(this.memory);

  LearningMemory memory;
  final List<LearningMemory> saves = <LearningMemory>[];
  bool failLoad = false;

  static const User user = User(
    id: 'u-memory',
    email: 'memory@edu.cn',
    nickname: '同学',
  );

  @override
  Future<LearningMemory> getLearningMemory() async {
    if (failLoad) throw StateError('network unavailable');
    return memory;
  }

  @override
  Future<LearningMemory> saveLearningMemory(LearningMemory value) async {
    saves.add(value);
    memory = value;
    return value;
  }

  @override
  Future<User> signIn({
    required String email,
    required String password,
  }) async => user;

  @override
  Future<EmailCodeSentResult> sendEmailCode({required String email}) async =>
      const EmailCodeSentResult(sent: true, expireMinutes: 5, resendAfter: 60);

  @override
  Future<User> signInWithCode({
    required String email,
    required String code,
    String? deviceName,
  }) async => user;

  @override
  Future<RegistrationStatus> registrationStatus() async =>
      const RegistrationStatus(
        enabled: false,
        mode: RegistrationMode.inviteOnly,
      );

  @override
  Future<User> signUp({
    required String email,
    required String password,
    String? displayName,
    String? deviceName,
  }) async => user;

  @override
  Future<void> signOut() async {}

  @override
  Future<bool> hasSession() async => true;

  @override
  Future<User?> currentUser() async => user;

  @override
  Future<User> updatePreferences({
    bool? dailyBriefing,
    bool? nightMute,
    bool? autoRecord,
  }) async => user;

  @override
  Future<String> exportAccountData() async => '';

  @override
  Future<void> deletePermanently({
    required String password,
    required String confirmation,
  }) async {}
}

void main() {
  test('学习记忆解析会清理空项并限制最多 20 条', () {
    final memory = LearningMemory.fromJson(<String, dynamic>{
      'enabled': true,
      'items': <Object>[' 先提示再答案 ', '', 42, '第二条'],
    });

    expect(memory.enabled, isTrue);
    expect(memory.items, <String>['先提示再答案', '第二条']);
    expect(memory.toJson()['enabled'], isTrue);
  });

  testWidgets('添加偏好只修改草稿，点击保存后才写入账号', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = FakeAuthRepository(LearningMemory.empty);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: const MaterialApp(home: LearningMemoryPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('还没有保存学习偏好'), findsOneWidget);
    expect(find.text('已保存'), findsOneWidget);

    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '讲错题时先给一步提示');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(find.text('讲错题时先给一步提示'), findsOneWidget);
    expect(auth.saves, isEmpty);
    expect(find.text('保存修改'), findsOneWidget);

    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();

    expect(auth.saves, hasLength(1));
    expect(auth.saves.single.enabled, isFalse);
    expect(auth.saves.single.items, <String>['讲错题时先给一步提示']);
    expect(find.text('已保存'), findsOneWidget);
  });

  testWidgets('关闭后保存保留条目，删除与清空均只先改草稿', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = FakeAuthRepository(
      const LearningMemory(enabled: true, items: <String>['晚上复习', '先列重点']),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: const MaterialApp(home: LearningMemoryPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    expect(auth.saves.last.enabled, isFalse);
    expect(auth.saves.last.items, hasLength(2));

    await tester.tap(find.byTooltip('删除这条偏好').first);
    await tester.pump();
    expect(find.text('晚上复习'), findsNothing);
    expect(auth.saves, hasLength(1));

    await tester.tap(find.text('清空全部偏好'));
    await tester.pumpAndSettle();
    expect(find.text('清空全部学习偏好？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('先列重点'), findsOneWidget);

    await tester.tap(find.text('清空全部偏好'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空').last);
    await tester.pumpAndSettle();
    expect(find.text('还没有保存学习偏好'), findsOneWidget);
    expect(auth.saves, hasLength(1));

    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    expect(auth.saves.last.enabled, isFalse);
    expect(auth.saves.last.items, isEmpty);
  });

  testWidgets('读取失败显示错误和重试，不显示虚假的空记忆', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = FakeAuthRepository(LearningMemory.empty)..failLoad = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: const MaterialApp(home: LearningMemoryPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('暂时无法读取学习记忆'), findsOneWidget);
    expect(find.text('还没有保存学习偏好'), findsNothing);

    auth.failLoad = false;
    await tester.tap(find.text('重新加载'));
    await tester.pumpAndSettle();
    expect(find.text('还没有保存学习偏好'), findsOneWidget);
  });
}
