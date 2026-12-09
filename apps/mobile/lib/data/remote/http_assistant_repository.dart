/// 学委问答 HTTP 实现。
library;

import 'package:dio/dio.dart';

import '../../domain/assistant.dart';
import 'api_client.dart';

/// 连接后端 `/assistant/chat`
class HttpAssistantRepository implements AssistantRepository {
  const HttpAssistantRepository(this._api);

  final ApiClient _api;

  @override
  Future<AssistantAnswer> ask({
    required String question,
    required List<AssistantChatMessage> history,
    String? conversationId,
    String? courseId,
  }) async {
    final json = await _api.post<Map<String, dynamic>>(
      '/assistant/chat',
      // AI 生成可能比普通 CRUD 慢，单独放宽接收超时。
      options: Options(receiveTimeout: const Duration(seconds: 90)),
      data: <String, dynamic>{
        'question': question.trim(),
        // 只带最近 6 条，减少上下文体积；事实数据由后端实时读取。
        'history': history.length > 6
            ? history
                  .sublist(history.length - 6)
                  .map((m) => m.toJson())
                  .toList()
            : history.map((m) => m.toJson()).toList(),
        'auto_create_conversation': true,
        ?conversationId: conversationId,
        ?courseId: courseId,
      },
    );
    return AssistantAnswer.fromJson(json);
  }

  /// 获取最近更新的问答会话。
  @override
  Future<List<AssistantConversation>> conversations({int limit = 30}) async {
    final items = await _api.get<List<dynamic>>(
      '/assistant/conversations',
      query: <String, dynamic>{'limit': limit},
    );
    return items
        .whereType<Map>()
        .map(
          (item) =>
              AssistantConversation.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList();
  }

  /// 读取指定会话，并保留每条回答的来源快照。
  @override
  Future<List<AssistantChatMessage>> conversationMessages(String id) async {
    final json = await _api.get<Map<String, dynamic>>(
      '/assistant/conversations/$id',
    );
    final messages = json['messages'];
    return messages is List
        ? messages
              .whereType<Map>()
              .map(
                (item) => AssistantChatMessage.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList()
        : const <AssistantChatMessage>[];
  }

  /// 删除一条历史会话；消息随会话一并清理。
  @override
  Future<void> deleteConversation(String id) async {
    await _api.delete<void>('/assistant/conversations/$id');
  }
}
