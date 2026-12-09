/// 公开法律文档阅读页：加载、失败重试和正文展示。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/page_scaffold.dart';
import '../../domain/legal.dart';

/// 按文档类型缓存公开法律文本。
final legalDocumentProvider =
    FutureProvider.family<LegalDocument, LegalDocumentType>(
      (ref, type) => ref.watch(legalRepositoryProvider).document(type),
    );

/// 用户协议或隐私政策页面。
class LegalDocumentPage extends ConsumerWidget {
  const LegalDocumentPage({super.key, required this.type});

  /// 当前展示的文档类型。
  final LegalDocumentType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = XueweiColors.of(context);
    final document = ref.watch(legalDocumentProvider(type));

    return DetailScaffold(
      title: type.displayName,
      subtitle: '内测版本，请仔细阅读',
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.page),
        child: AsyncView<LegalDocument>(
          value: document,
          errorLabel: '法律文档加载失败',
          onRetry: () => ref.invalidate(legalDocumentProvider(type)),
          builder: (data) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  data.title,
                  style: AppText.headline.copyWith(color: c.ink),
                ),
                const SizedBox(height: Gap.sm),
                Text(
                  <String>[
                    if (data.version.isNotEmpty) '版本 ${data.version}',
                    if (data.effectiveDate != null)
                      '生效日期 ${data.effectiveDate}',
                  ].join(' · '),
                  style: AppText.caption.copyWith(color: c.pencil),
                ),
                const SizedBox(height: Gap.xl),
                if (data.sections.isEmpty)
                  Text(
                    '暂无正文内容，请稍后重试或联系管理员。',
                    style: AppText.body.copyWith(color: c.pencil),
                  ),
                for (var i = 0; i < data.sections.length; i++)
                  _LegalSectionView(section: data.sections[i], index: i),
                const SizedBox(height: Gap.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    LineIcon(AppIcons.shield, size: 14, color: c.pencilFaint),
                    const SizedBox(width: Gap.sm),
                    Expanded(
                      child: Text(
                        '如对本协议或个人信息处理有疑问，可通过管理员提供的联系方式咨询。',
                        style: AppText.caption.copyWith(color: c.pencilFaint),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 单个法律章节，统一段落和项目符号的纸感排版。
class _LegalSectionView extends StatelessWidget {
  const _LegalSectionView({required this.section, required this.index});

  /// 章节数据。
  final LegalSection section;

  /// 章节序号，从 0 开始。
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            section.heading.isEmpty ? '第 ${index + 1} 条' : section.heading,
            style: AppText.bodyStrong.copyWith(
              color: c.ink,
              fontSize: 17,
              height: 1.4,
            ),
          ),
          const SizedBox(height: Gap.md),
          for (final paragraph in section.paragraphs)
            Padding(
              padding: const EdgeInsets.only(bottom: Gap.md),
              child: Text(
                paragraph,
                style: AppText.bodySm.copyWith(color: c.inkSoft, height: 1.75),
              ),
            ),
          for (final bullet in section.bullets)
            Padding(
              padding: const EdgeInsets.only(bottom: Gap.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.only(top: 8, right: Gap.md),
                    decoration: BoxDecoration(
                      color: c.blue,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      bullet,
                      style: AppText.bodySm.copyWith(
                        color: c.inkSoft,
                        height: 1.7,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
