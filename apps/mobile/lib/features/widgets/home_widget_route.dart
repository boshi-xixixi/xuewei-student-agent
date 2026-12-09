/// 处理桌面小组件点击带来的页面跳转。
library;

/// 将 home_widget 回传的 URI 转成 App 内部路由。
///
/// 支持 `xuewei://courses`、`xuewei://todos`，也兼容直接传入 `/courses`。
/// 无法识别的链接返回 null，由 App 保持当前页面，避免跳到空白路由。
String? routeFromHomeWidgetUri(Uri? uri) {
  if (uri == null) return null;

  final host = uri.host.isEmpty ? uri.path : uri.host;
  final path = host.startsWith('/') ? host : '/$host';
  return switch (path) {
    '/courses' || '/timetable' => '/courses?view=week',
    '/todos' || '/todo' => '/todos',
    '/notice' || '/notices' => '/notice',
    '/record' => '/record',
    _ => null,
  };
}
