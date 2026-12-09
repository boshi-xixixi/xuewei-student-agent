/// 题目模型、列表和 OCR 编辑保存测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/data/remote/question_book_repository.dart';
import 'package:xuewei_mobile/domain/question_book.dart';
import 'package:xuewei_mobile/features/profile/question_book_page.dart';
import 'package:xuewei_mobile/features/profile/question_editor_page.dart';

/// 内存题目仓库，验证编辑保存行为，不访问真实 OCR。
class FakeQuestionBookRepository implements QuestionBookRepository {
  final List<QuestionItem> items = <QuestionItem>[];
  final List<({String id, String type, String stem, String answer, String analysis})> updates =
      <({String id, String type, String stem, String answer, String analysis})>[];
  int createCalls = 0;

  @override
  Future<List<QuestionItem>> list({String type = 'wrong'}) async {
    return items.where((item) => type == 'all' || item.type == type).toList();
  }

  @override
  Future<QuestionItem> create({
    required String type,
    required String stem,
    String? answer,
    String? analysis,
  }) async {
    createCalls += 1;
    final item = QuestionItem(
      id: 'question-new',
      type: type,
      stem: stem,
      answer: answer,
      analysis: analysis,
      tags: const <String>[],
      mediaCount: 0,
      createdAt: DateTime(2026, 12, 8),
    );
    items.add(item);
    return item;
  }

  @override
  Future<QuestionItem> update(
    String id, {
    String? type,
    String? stem,
    String? answer,
    String? analysis,
  }) async {
    updates.add((
      id: id,
      type: type ?? 'wrong',
      stem: stem ?? '',
      answer: answer ?? '',
      analysis: analysis ?? '',
    ));
    return QuestionItem(
      id: id,
      type: 'wrong',
      stem: stem ?? '',
      answer: answer,
      analysis: analysis,
      tags: const <String>[],
      mediaCount: 1,
      createdAt: DateTime(2026, 12, 8),
    );
  }

  @override
  Future<String> uploadImage(
    String questionId,
    String filePath,
    String fileName,
  ) async => 'media-1';

  @override
  Future<OcrCandidate> recognizeImage(String questionId, String mediaId) async {
    return const OcrCandidate(mediaId: 'media-1', text: 'OCR 候选');
  }
}

void main() {
  test('题目模型区分错题、图片空题干和答案', () {
    final item = QuestionItem.fromJson(<String, dynamic>{
      'id': 'q1',
      'question_type': 'wrong',
      'stem': '求极限',
      'answer': '1',
      'tags': <String>['高数'],
      'media': <Object>[],
      'created_at': '2026-12-08T08:00:00Z',
    });
    expect(item.isWrong, isTrue);
    expect(item.displayTitle, '求极限');
    expect(item.tags, <String>['高数']);

    const imageOnly = QuestionItem(
      id: 'q2',
      type: 'good',
      stem: '',
      answer: null,
      analysis: null,
      tags: <String>[],
      mediaCount: 1,
      createdAt: null,
    );
    expect(imageOnly.isWrong, isFalse);
    expect(imageOnly.displayTitle, '图片题目，待确认题干');
  });

  testWidgets('列表展示真实题目，空类型显示空态', (tester) async {
    tester.view.physicalSize = const Size(390, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = FakeQuestionBookRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [questionBookRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(home: QuestionBookPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏题目'), findsOneWidget);

    repository.items.add(
      const QuestionItem(
        id: 'q1',
        type: 'wrong',
        stem: '求 sin(x)/x 的极限',
        answer: '1',
        analysis: null,
        tags: <String>[],
        mediaCount: 1,
        createdAt: null,
      ),
    );
    await tester.tap(find.text('好题'));
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏题目'), findsOneWidget);
    await tester.tap(find.text('错题'));
    await tester.pumpAndSettle();
    expect(find.text('求 sin(x)/x 的极限'), findsOneWidget);
    expect(find.text('答案：1'), findsOneWidget);
  });

  testWidgets('已有题目编辑后保存，不调用 OCR 或伪造答案', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = FakeQuestionBookRepository();
    const question = QuestionItem(
      id: 'q-existing',
      type: 'wrong',
      stem: '原始题干',
      answer: '',
      analysis: '',
      tags: <String>[],
      mediaCount: 1,
      createdAt: null,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [questionBookRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(
          home: QuestionEditorPage(question: question),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), '核对后的题干');
    await tester.enterText(find.byType(TextField).at(1), '确认答案 A');
    await tester.tap(find.text('当前：错题'));
    await tester.pump();
    await tester.tap(find.text('保存题目'));
    await tester.pumpAndSettle();

    expect(repository.updates, hasLength(1));
    expect(repository.updates.single.id, 'q-existing');
    expect(repository.updates.single.type, 'good');
    expect(repository.updates.single.stem, '核对后的题干');
    expect(repository.updates.single.answer, '确认答案 A');
    expect(repository.createCalls, 0);
  });

  testWidgets('新题目题干为空时阻止保存，填写后才创建', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = FakeQuestionBookRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [questionBookRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(home: QuestionEditorPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('保存题目'));
    await tester.pump();
    expect(repository.createCalls, 0);
    expect(find.text('请先填写题干，或选择图片识别'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), '手动输入的题干');
    await tester.tap(find.text('保存题目'));
    await tester.pumpAndSettle();
    expect(repository.createCalls, 1);
  });
}
