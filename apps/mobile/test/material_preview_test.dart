/// 课件预览类型判断测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/features/courses/material_preview_page.dart';

void main() {
  test('PDF、图片和文本分别使用内置预览', () {
    expect(materialPreviewKind('第三章.pdf'), MaterialViewKind.pdf);
    expect(materialPreviewKind('板书.PNG'), MaterialViewKind.image);
    expect(materialPreviewKind('重点.md'), MaterialViewKind.text);
    expect(materialPreviewKind('数据.csv'), MaterialViewKind.text);
  });

  test('Office 和未知格式使用外部应用兜底', () {
    expect(materialPreviewKind('课件.pptx'), MaterialViewKind.unsupported);
    expect(materialPreviewKind('作业.docx'), MaterialViewKind.unsupported);
    expect(materialPreviewKind('表格.xlsx'), MaterialViewKind.unsupported);
    expect(materialPreviewKind('没有扩展名'), MaterialViewKind.unsupported);
  });
}
