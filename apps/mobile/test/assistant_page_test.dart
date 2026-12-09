/// 问答页历史会话与上下文建议的组件测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/data/mock/mock_assistant_repository.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/domain/repositories.dart';
import 'package:xuewei_mobile/features/assistant/assistant_page.dart';

void main() {
  testWidgets('历史会话恢复回答与来源，新问答可清空', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          assistantRepositoryProvider.overrideWithValue(
            const MockAssistantRepository(),
          ),
          ddlListProvider.overrideWith((ref) async => const <Ddl>[]),
          pendingNoticesProvider.overrideWith((ref) async => const <Notice>[]),
          recordingsProvider.overrideWith(
            (ref) async => const <RecordingSummary>[],
          ),
          minutesListProvider.overrideWith((ref) async => const <Minutes>[]),
          todaySessionsProvider.overrideWith(
            (ref) async => const <CourseSession>[],
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          locale: Locale('zh', 'CN'),
          supportedLocales: <Locale>[Locale('zh', 'CN')],
          home: AssistantPage(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('现在可以这样开始'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('历史问答'));
    await tester.pumpAndSettle();
    expect(find.text('高数作业怎么安排'), findsOneWidget);

    await tester.tap(find.text('高数作业怎么安排'));
    await tester.pumpAndSettle();

    expect(find.text('今晚先写哪科比较好？'), findsOneWidget);
    expect(find.textContaining('演示模式建议先完成今天截止'), findsOneWidget);
    expect(find.text('高数作业 · 第 8 章习题 1-10'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('新问答'));
    await tester.pumpAndSettle();
    expect(find.text('今晚先写哪科比较好？'), findsNothing);
    expect(find.text('现在可以这样开始'), findsOneWidget);
  });
}
