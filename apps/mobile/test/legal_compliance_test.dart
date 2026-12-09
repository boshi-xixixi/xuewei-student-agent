/// 法律状态解析与录音前授权交互测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/theme/app_theme.dart';
import 'package:xuewei_mobile/core/widgets/buttons.dart';
import 'package:xuewei_mobile/domain/legal.dart';
import 'package:xuewei_mobile/features/record/recording_consent.dart';

void main() {
  test('法律状态保留版本、接受标记与年龄段', () {
    final status = LegalStatus.fromJson(<String, dynamic>{
      'required_versions': <String, dynamic>{
        'terms': '2026.12-v1',
        'privacy': '2026.12-v1',
      },
      'accepted': <String, dynamic>{'terms': true, 'privacy': false},
      'needs_acceptance': true,
      'latest_age_group': 'minor_14_17',
    });

    expect(status.needsAcceptance, isTrue);
    expect(status.accepted['privacy'], isFalse);
    expect(status.versionFor('terms'), '2026.12-v1');
    expect(status.latestAgeGroup, 'minor_14_17');
  });

  test('法律文档解析章节段落与项目符号', () {
    final document = LegalDocument.fromJson(<String, dynamic>{
      'document_type': 'privacy',
      'title': '隐私政策',
      'version': '2026.12-v1',
      'sections': <dynamic>[
        <String, dynamic>{
          'heading': '录音',
          'paragraphs': <dynamic>['仅你可见'],
          'bullets': <dynamic>['原音按期清理'],
        },
      ],
    });

    expect(document.sections.single.heading, '录音');
    expect(document.sections.single.paragraphs.single, '仅你可见');
    expect(document.sections.single.bullets.single, '原音按期清理');
  });

  testWidgets('录音授权前两项必选，AI 不勾选也可仅录音', (tester) async {
    RecordingConsentResult? result;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showRecordingConsentDialog(
                  context,
                  voiceQuestion: false,
                );
              },
              child: const Text('打开授权'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开授权'));
    await tester.pumpAndSettle();

    PrimaryButton confirmButton() =>
        tester.widget<PrimaryButton>(find.byType(PrimaryButton));
    expect(confirmButton().onTap, isNull);

    await tester.tap(find.byType(Checkbox).at(0));
    await tester.pump();
    expect(confirmButton().onTap, isNull);

    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pump();
    expect(confirmButton().onTap, isNotNull);

    await tester.tap(find.text('确认并继续'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.aiProcessingConfirmed, isFalse);
  });
}
