/// 桌面小组件的路由与课程摘要选择测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/features/widgets/home_widget_route.dart';
import 'package:xuewei_mobile/features/widgets/home_widget_sync.dart';

void main() {
  test('桌面 URI 能映射到课程和待办页面', () {
    expect(
      routeFromHomeWidgetUri(Uri.parse('xuewei://courses')),
      '/courses?view=week',
    );
    expect(routeFromHomeWidgetUri(Uri.parse('xuewei://todos')), '/todos');
    expect(routeFromHomeWidgetUri(Uri.parse('xuewei://notice')), '/notice');
    expect(routeFromHomeWidgetUri(null), isNull);
    expect(routeFromHomeWidgetUri(Uri.parse('xuewei://unknown')), isNull);
  });

  test('组件 Provider 名称与原生类保持一致', () {
    expect(kHomeWidgetProviderName, 'XueweiTodayWidgetProvider');
    expect(HomeWidgetKeys.courseTitle, 'widget_course_title');
    expect(HomeWidgetKeys.todoTitle, 'widget_todo_title');
  });
}
