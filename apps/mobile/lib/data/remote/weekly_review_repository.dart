/// 周报与周目标的真实 HTTP 数据访问。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/weekly_review.dart';
import 'api_client.dart';

/// 周报仓库接口，测试可替换为内存实现。
abstract interface class WeeklyReviewRepository {
  /// 读取指定周（周一日期）的真实统计。
  Future<WeeklyReport> report(String weekStart);

  /// 读取指定周目标及最新进度。
  Future<WeeklyGoals> goals(String weekStart);

  /// 整份保存目标、确认状态和本周复盘。
  Future<WeeklyGoals> saveGoals(
    String weekStart, {
    required List<WeeklyGoal> goals,
    required bool confirmed,
    required String reflection,
  });
}

/// 使用 `/insights` 接口的实现；所有周起止由后端归一化。
class HttpWeeklyReviewRepository implements WeeklyReviewRepository {
  HttpWeeklyReviewRepository(this._api);

  final ApiClient _api;

  @override
  Future<WeeklyReport> report(String weekStart) async {
    final json = await _api.get<Map<String, dynamic>>(
      '/insights/weekly',
      query: <String, dynamic>{'week_start': weekStart},
    );
    return WeeklyReport.fromJson(json);
  }

  @override
  Future<WeeklyGoals> goals(String weekStart) async {
    final json = await _api.get<Map<String, dynamic>>(
      '/insights/weekly/goals',
      query: <String, dynamic>{'week_start': weekStart},
    );
    return WeeklyGoals.fromJson(json);
  }

  @override
  Future<WeeklyGoals> saveGoals(
    String weekStart, {
    required List<WeeklyGoal> goals,
    required bool confirmed,
    required String reflection,
  }) async {
    final json = await _api.put<Map<String, dynamic>>(
      '/insights/weekly/goals',
      query: <String, dynamic>{'week_start': weekStart},
      data: <String, dynamic>{
        'goals': [for (final goal in goals) goal.toSaveJson()],
        'confirmed': confirmed,
        'reflection': reflection,
      },
    );
    return WeeklyGoals.fromJson(json);
  }
}

/// 周报仓库 Provider；Mock 模式也要求测试显式覆盖，不生成虚假学习统计。
final weeklyReviewRepositoryProvider = Provider<WeeklyReviewRepository>((ref) {
  return HttpWeeklyReviewRepository(ref.watch(apiClientProvider));
});
