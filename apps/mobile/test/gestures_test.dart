/// 手势组件测试：主 Tab 横滑与待办滑动操作。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/widgets/gestures.dart';

/// 构建基础测试环境。
Widget _wrap(Widget child) {
  return MaterialApp(
    theme: ThemeData(brightness: Brightness.light),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  testWidgets('主页面向左滑下一个 Tab，向右滑上一个 Tab', (tester) async {
    var previous = 0;
    var next = 0;
    await tester.pumpWidget(
      _wrap(
        TabSwipeScope(
          onPrevious: () => previous++,
          onNext: () => next++,
          child: const Text('当前页面'),
        ),
      ),
    );

    await tester.fling(find.text('当前页面'), const Offset(-360, 0), 1000);
    await tester.pumpAndSettle();
    expect(next, 1);
    expect(previous, 0);

    await tester.fling(find.text('当前页面'), const Offset(360, 0), 1000);
    await tester.pumpAndSettle();
    expect(previous, 1);
    expect(next, 1);
  });

  testWidgets('待办右滑执行完成，左滑执行删除', (tester) async {
    var primary = 0;
    var destructive = 0;
    await tester.pumpWidget(
      _wrap(
        SwipeActionTile(
          primaryLabel: '完成',
          onPrimary: () async => primary++,
          onDestructive: () async => destructive++,
          child: const SizedBox(width: 320, height: 80, child: Text('高数作业')),
        ),
      ),
    );

    await tester.fling(find.text('高数作业'), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(primary, 1);
    expect(destructive, 0);

    await tester.fling(find.text('高数作业'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(primary, 1);
    expect(destructive, 1);
  });
}
