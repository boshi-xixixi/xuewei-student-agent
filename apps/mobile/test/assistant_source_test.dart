/// 学委问答来源定位字段的解析与兼容性测试。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/domain/assistant.dart';

void main() {
  test('纪要来源区分纪要 ID 与录音 ID，并保留课程定位', () {
    final source = AssistantSource.fromJson(<String, dynamic>{
      'type': 'minutes',
      'id': 'minute-1',
      'recording_id': 'recording-1',
      'course_id': 'course-1',
      'title': '偏导数',
      'quote': '今天讲第三章',
    });

    expect(source, isNotNull);
    expect(source!.id, 'minute-1');
    expect(source.recordingId, 'recording-1');
    expect(source.courseId, 'course-1');
    expect(source.quote, '今天讲第三章');
  });

  test('课件来源保留资料 ID，不能把检索分块 ID 当资料 ID', () {
    final source = AssistantSource.fromJson(<String, dynamic>{
      'type': 'material',
      'id': 'chunk-1',
      'title': '高数第三章.pdf',
      'material_id': 'material-1',
      'material_name': '高数第三章.pdf',
      'course_id': 'course-1',
      'page_start': 12,
      'page_end': 13,
    });

    expect(source, isNotNull);
    expect(source!.materialId, 'material-1');
    expect(source.materialName, '高数第三章.pdf');
    expect(source.pageStart, 12);
    expect(source.pageEnd, 13);
  });

  test('旧后端缺少定位字段时仍可展示来源和历史消息', () {
    final source = AssistantSource.fromJson(<String, dynamic>{
      'type': 'notice',
      'id': 'notice-1',
      'title': '高等数学通知',
    });
    expect(source, isNotNull);
    expect(source!.recordingId, isNull);
    expect(source.courseId, isNull);
    expect(source.quote, isNull);

    final message = AssistantChatMessage.fromJson(<String, dynamic>{
      'role': 'assistant',
      'content': '先核对通知。',
      'sources': <dynamic>[
        <String, dynamic>{'type': 'notice', 'id': 'notice-1', 'title': '通知'},
      ],
    });
    expect(message.sources.single.id, 'notice-1');
    expect(message.model, isNull);
  });

  test('会话响应解析后端返回的会话 ID', () {
    final answer = AssistantAnswer.fromJson(<String, dynamic>{
      'answer': '先处理最近截止的待办。',
      'sources': <dynamic>[],
      'model': 'test',
      'conversation_id': 'conversation-1',
    });
    expect(answer.conversationId, 'conversation-1');
  });
}
