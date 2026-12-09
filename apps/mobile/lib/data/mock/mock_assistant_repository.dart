/// 学委问答 Mock 实现，仅用于 `USE_MOCK=true` 的界面演示。
library;

import '../../domain/assistant.dart';

/// 基于预置演示数据返回固定回答，不冒充真实模型。
class MockAssistantRepository implements AssistantRepository {
  const MockAssistantRepository();

  static const _conversationId = 'mock-conversation';

  @override
  Future<AssistantAnswer> ask({
    required String question,
    required List<AssistantChatMessage> history,
    String? conversationId,
    String? courseId,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 650));
    return AssistantAnswer(
      answer:
          '演示模式：你可以先处理最近截止的高数作业，再准备数据结构实验报告。'
          '连接真实后端后，学委会根据你的课表、待办和通知回答。',
      sources: const <AssistantSource>[
        AssistantSource(
          type: 'ddl',
          id: 'mock-ddl',
          title: '高数作业 · 第 8 章习题 1-10',
          detail: '今天截止',
        ),
      ],
      model: 'mock',
      scope: '演示数据',
      conversationId: conversationId ?? _conversationId,
    );
  }

  /// Mock 只提供一条本地会话摘要。
  @override
  Future<List<AssistantConversation>> conversations({int limit = 30}) async {
    return <AssistantConversation>[
      AssistantConversation(
        id: _conversationId,
        title: '高数作业怎么安排',
        updatedAt: DateTime.now(),
      ),
    ];
  }

  /// 返回可用于检查历史消息样式的固定问答。
  @override
  Future<List<AssistantChatMessage>> conversationMessages(String id) async {
    return const <AssistantChatMessage>[
      AssistantChatMessage(role: 'user', content: '今晚先写哪科比较好？'),
      AssistantChatMessage(
        role: 'assistant',
        content: '演示模式建议先完成今天截止的高数作业，再处理实验报告。',
        sources: <AssistantSource>[
          AssistantSource(
            type: 'ddl',
            id: 'mock-ddl',
            title: '高数作业 · 第 8 章习题 1-10',
          ),
        ],
      ),
    ];
  }

  /// Mock 删除不持久化，直接完成。
  @override
  Future<void> deleteConversation(String id) async {}
}
