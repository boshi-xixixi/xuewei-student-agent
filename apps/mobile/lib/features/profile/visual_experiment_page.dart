/// 首页 A/B/马克笔实验：账号分流、本机回退、建议反馈和指标边界说明。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/icons.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../data/local/app_preferences.dart';
import '../../domain/experiment.dart';

/// 视觉实验页。
class VisualExperimentPage extends ConsumerWidget {
  const VisualExperimentPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final settings = ref.watch(homeVisualProvider);
    final notifier = ref.read(homeVisualProvider.notifier);

    return DetailScaffold(
      title: '首页视觉实验',
      subtitle: '同一套数据与功能，只比较信息组织和视觉强调',
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _VariantCard(
              label: 'A',
              title: '纸感流式',
              description: '保留现有顺序：今日摘要、下一步、常用功能和待办。',
              selected: settings.layout == HomeLayoutVariant.paper,
              highlights: const <String>['低干扰', '熟悉的单列阅读', '适合快速扫待办'],
              onTap: () => notifier.setLayout(HomeLayoutVariant.paper),
            ),
            const SizedBox(height: Gap.md),
            _VariantCard(
              label: 'B',
              title: 'Bento 工作台',
              description: '突出下一步，课程、待办、复习和专注分块展示。',
              selected: settings.layout == HomeLayoutVariant.bento,
              highlights: const <String>['模块化', '核心指标更靠前', '适合安排今晚学习'],
              onTap: () => notifier.setLayout(HomeLayoutVariant.bento),
            ),
            const SizedBox(height: Gap.xl),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('账号实验与手动选择', style: AppText.bodyStrong),
                  const SizedBox(height: Gap.xs),
                  Text(
                    _experimentStatusText(settings),
                    style: AppText.caption.copyWith(
                      color: c.pencil,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: Gap.md),
                  Wrap(
                    spacing: Gap.sm,
                    runSpacing: Gap.sm,
                    children: <Widget>[
                      for (final variant in const <String>[
                        'a',
                        'b',
                        'b_marker',
                      ])
                        ChoiceChip(
                          label: Text(_variantLabel(variant)),
                          selected: settings.analyticsGroup == variant,
                          onSelected: (_) => notifier.chooseVariant(variant),
                        ),
                    ],
                  ),
                  const SizedBox(height: Gap.md),
                  if (settings.experimentActive &&
                      (settings.experimentSource == ExperimentSource.manual ||
                          settings.experimentSource == ExperimentSource.auto))
                    SecondaryButton(
                      label: '清除手动选择并恢复自动',
                      onTap: notifier.leaveExperiment,
                    )
                  else
                    PrimaryButton(
                      label: '读取账号自动分组',
                      icon: AppIcons.target,
                      onTap: () async {
                        final group = await notifier.enrollExperiment();
                        if (context.mounted) {
                          final source = ref
                              .read(homeVisualProvider)
                              .experimentSource;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('当前分组：$group（${source.value}）'),
                            ),
                          );
                        }
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: Gap.md),
            AppCard(
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '已减少 ${settings.mutedKinds.length} 类首页建议',
                      style: AppText.bodySm,
                    ),
                  ),
                  TextButton(
                    onPressed: settings.mutedKinds.isEmpty
                        ? null
                        : notifier.restoreSuggestions,
                    child: const Text('恢复'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gap.md),
            AppCard(
              child: _MarkerSwitch(
                value: settings.markerEmphasis,
                enabled: settings.layout == HomeLayoutVariant.bento,
                onChanged: notifier.setMarkerEmphasis,
              ),
            ),
            const SizedBox(height: Gap.xl),
            Container(
              padding: const EdgeInsets.all(Gap.lg),
              decoration: BoxDecoration(
                color: c.blueWash.withValues(alpha: 0.55),
                borderRadius: Radii.cardBr,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('当前实验边界', style: AppText.bodyStrong),
                  const SizedBox(height: Gap.sm),
                  Text(
                    '登录后优先使用账号级稳定分组和手动选择，同一账号在其他设备登录也会沿用。'
                    '网络失败时可暂时使用本机缓存或明确的本机选择，来源会标记为 manual_local，'
                    '不会冒充服务端 auto；恢复网络后可重新读取账号配置。\n\n'
                    '实验仅上报 experiment_key、variant、source、建议类型、操作和匿名目标摘要，'
                    '不发送待办标题、聊天正文或录音内容。目前可分析首页曝光、建议点击和待办完成，'
                    '尚无次日/7 日留存及显著性结论，不能直接宣布某版胜出。',
                    style: AppText.caption.copyWith(
                      color: c.inkSoft,
                      height: 1.65,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gap.xl),
            PrimaryButton(
              label: '回到首页查看',
              icon: AppIcons.arrowLeft,
              onTap: () => context.go('/assistant'),
            ),
          ],
        ),
      ),
    );
  }
}

String _variantLabel(String variant) => switch (variant) {
  'a' => 'A · 纸感流式',
  'b' => 'B · Bento',
  'b_marker' => 'B+马克笔',
  _ => variant,
};

String _experimentStatusText(HomeVisualSettings settings) {
  final variant = settings.experimentGroup;
  if (variant == null) return '当前使用本机布局，尚未选择实验分组。';
  return switch (settings.experimentSource) {
    ExperimentSource.auto => '账号自动分组：$variant。同一账号保持稳定，清除手动选择后恢复此分组。',
    ExperimentSource.manual => '账号手动选择：$variant。实验关闭时手动预览仍保留，且不计入自动实验。',
    ExperimentSource.manualLocal =>
      settings.experimentSessionConfirmed
          ? '本机手动选择/离线回退：$variant，来源 manual_local；请求成功后会保存到账号。'
          : '正在使用本机缓存：$variant，本次尚未确认账号配置，不会上报为 auto。',
    ExperimentSource.defaultSource => '服务端默认回退：$variant。实验未开启或当前账号未命中流量，可手动预览。',
    ExperimentSource.unknown => '当前显示缓存布局：$variant，尚未确认账号实验配置，暂不参与自动统计。',
  };
}

/// 单个视觉方案选择卡。
class _VariantCard extends StatelessWidget {
  const _VariantCard({
    required this.label,
    required this.title,
    required this.description,
    required this.highlights,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String title;
  final String description;
  final List<String> highlights;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return AppCard(
      onTap: onTap,
      borderColor: selected ? c.blue : null,
      borderWidth: selected ? 1.6 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: selected ? c.blue : c.paperSunken,
                  borderRadius: Radii.controlBr,
                ),
                child: Center(
                  child: Text(
                    label,
                    style: AppText.headline.copyWith(
                      color: selected ? c.onBlue : c.pencil,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: Gap.md),
              Expanded(child: Text(title, style: AppText.bodyStrong)),
              if (selected)
                LineIcon(AppIcons.circleCheck, size: 20, color: c.blue),
            ],
          ),
          const SizedBox(height: Gap.md),
          Text(
            description,
            style: AppText.bodySm.copyWith(color: c.inkSoft, height: 1.55),
          ),
          const SizedBox(height: Gap.md),
          Wrap(
            spacing: Gap.xs,
            runSpacing: Gap.xs,
            children: <Widget>[
              for (final item in highlights)
                AppTag(item, tone: selected ? TagTone.blue : TagTone.neutral),
            ],
          ),
        ],
      ),
    );
  }
}

/// 马克笔强调开关；A 版保留原荧光笔提醒，不重复叠加。
class _MarkerSwitch extends StatelessWidget {
  const _MarkerSwitch({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('少量马克笔强调', style: AppText.bodyStrong),
                const SizedBox(height: 3),
                Text(
                  enabled ? '只强调“下一步”和“今晚计划”，不铺满卡片' : '切换到 B 版后可开启；A 版保留原有提醒样式',
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
              ],
            ),
          ),
          Switch(
            value: value && enabled,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    );
  }
}
