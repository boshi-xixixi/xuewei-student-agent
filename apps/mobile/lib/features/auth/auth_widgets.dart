/// 学委 · 登录与注册共用的品牌及协议组件
library;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/theme/app_typography.dart';
import '../../core/widgets/cards.dart';
import '../../domain/legal.dart';

import 'package:go_router/go_router.dart';

/// 登录、注册页顶部的品牌说明。
class AuthBrandHero extends StatelessWidget {
  const AuthBrandHero({super.key});

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);

    return Row(
      children: <Widget>[
        const XueweiAvatar(size: 64, label: '学', showRing: true),
        const SizedBox(width: Gap.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('学委', style: AppText.title.copyWith(color: c.ink)),
              const SizedBox(height: 2),
              Text(
                '课程、作业和通知，一处管好。',
                style: AppText.bodySm.copyWith(color: c.pencil),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 认证前的协议提示与公开文档入口；不替代登录后的主动同意。
class AuthLegalNotice extends StatelessWidget {
  const AuthLegalNotice({super.key, this.prefix = '登录后需阅读并同意'});

  /// 提示前缀，用于区分登录和注册后的协议确认。
  final String prefix;

  @override
  Widget build(BuildContext context) {
    final c = XueweiColors.of(context);
    final base = AppText.caption.copyWith(color: c.pencil, height: 1.6);
    final link = base.copyWith(
      color: c.blue,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
      decorationColor: c.blue,
    );

    return Text.rich(
      textAlign: TextAlign.center,
      TextSpan(
        text: prefix,
        style: base,
        children: <InlineSpan>[
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: _DocumentLink(
              label: '《用户协议》',
              type: LegalDocumentType.terms,
              style: link,
            ),
          ),
          TextSpan(text: '和', style: base),
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: _DocumentLink(
              label: '《隐私政策》',
              type: LegalDocumentType.privacy,
              style: link,
            ),
          ),
        ],
      ),
    );
  }
}

/// 可点击的协议文字链接。
class _DocumentLink extends StatelessWidget {
  const _DocumentLink({
    required this.label,
    required this.type,
    required this.style,
  });

  final String label;
  final LegalDocumentType type;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push('/legal/documents/${type.apiValue}'),
      child: Text(label, style: style),
    );
  }
}
