import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/domain/material.dart';

/// 课件问答 DTO 与资料状态测试。
void main() {
  test('资料只有 ready 且有分块时才可参与问答', () {
    CourseMaterial build(String status, int chunks) => CourseMaterial(
      id: 'm1',
      courseId: 'c1',
      name: '第三章.pdf',
      contentType: 'application/pdf',
      sizeBytes: 1024,
      createdAt: null,
      parseStatus: status,
      chunkCount: chunks,
    );

    expect(build('ready', 6).isReadyForQA, isTrue);
    expect(build('ready', 0).isReadyForQA, isFalse);
    expect(build('parsing', 6).isReadyForQA, isFalse);
    expect(build('failed', 0).isReadyForQA, isFalse);
  });

  test('资料 DTO 保留解析失败原因和分块数量', () {
    final failed = CourseMaterial.fromJson(<String, dynamic>{
      'id': 'm1',
      'course_id': 'c1',
      'original_name': '扫描版课件.pdf',
      'parse_status': 'failed',
      'parse_error': '未提取到文字，请重试或上传清晰版本',
      'chunk_count': 0,
    });

    expect(failed.parseStatus, 'failed');
    expect(failed.parseError, contains('未提取到文字'));
    expect(failed.isReadyForQA, isFalse);

    final ready = CourseMaterial.fromJson(<String, dynamic>{
      'id': 'm2',
      'course_id': 'c1',
      'original_name': '第三章.pdf',
      'parse_status': 'ready',
      'chunk_count': 8,
    });
    expect(ready.chunkCount, 8);
    expect(ready.isReadyForQA, isTrue);
  });

  test('问答引用保留课件名、页码和原文', () {
    final answer = CourseQAAnswer.fromJson(<String, dynamic>{
      'answer': '偏导数定义在第 12 页。',
      'sources': <Map<String, dynamic>>[
        <String, dynamic>{
          'material_id': 'm1',
          'material_name': '高数课件.pdf',
          'page_start': 12,
          'page_end': 13,
          'quote': '设函数 z=f(x,y)…',
        },
      ],
    });

    expect(answer.sources, hasLength(1));
    expect(answer.sources.single.pageLabel, contains('第 12-13 页'));
    expect(answer.sources.single.quote, contains('z=f'));
  });
}
