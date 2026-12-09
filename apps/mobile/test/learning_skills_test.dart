/// 学习技能的来源解析、题卡保存与费曼追问交互测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/domain/assistant.dart';
import 'package:xuewei_mobile/domain/learning_skill.dart';
import 'package:xuewei_mobile/domain/learning_skill_repository.dart';
import 'package:xuewei_mobile/domain/models.dart';
import 'package:xuewei_mobile/features/assistant/learning_quiz_card.dart';
import 'package:xuewei_mobile/features/assistant/learning_skills_panel.dart';

/// 可控的技能仓库：记录请求并返回预设结果，不访问网络或真实 AI。
class FakeLearningRepository implements LearningSkillRepository {
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];
  final List<ReviewCardDraft> cards = <ReviewCardDraft>[];
  int saveCalls = 0;

  @override
  Future<List<LearningSkill>> skills() async => LearningSkill.builtIn;

  @override
  Future<LearningSkillAnswer> chat({
    required String skillId,
    required String courseId,
    required String question,
    List<LearningHistoryTurn> history = const <LearningHistoryTurn>[],
    int? questionCount,
  }) async {
    requests.add(<String, dynamic>{
      'skill_id': skillId,
      'course_id': courseId,
      'question': question,
      'history': history.map((item) => item.toJson()).toList(),
      'question_count': questionCount,
    });
    if (skillId == 'feynman') return _feynmanAnswer();
    return _quizAnswer();
  }

  @override
  Future<void> saveReviewCard(ReviewCardDraft draft) async {
    saveCalls += 1;
    cards.add(draft);
  }
}

LearningQuizQuestion _question() => const LearningQuizQuestion(
  id: 'q1',
  prompt: '什么是偏导数？',
  answer: '固定其他变量后对一个变量求变化率。',
  explanation: '关键是固定其他变量。',
  knowledgePoint: '偏导数',
  sourceRef: 'material:chunk-1',
);

AssistantSource _source() => const AssistantSource(
  type: 'material',
  id: 'chunk-1',
  title: 'chapter3.txt',
  courseId: 'course-1',
  materialId: 'material-1',
  materialName: 'chapter3.txt',
  pageStart: 1,
  pageEnd: 1,
);

LearningSkillAnswer _quizAnswer() => LearningSkillAnswer(
  answer: '先回忆定义。',
  sources: <AssistantSource>[_source()],
  model: 'fake',
  skillId: 'quiz',
  courseId: 'course-1',
  learning: LearningContent(
    skillId: 'quiz',
    title: '偏导数自测',
    instruction: '先自己回答，再看答案。',
    questions: <LearningQuizQuestion>[_question()],
  ),
);

LearningSkillAnswer _feynmanAnswer() => const LearningSkillAnswer(
  answer: '固定其他变量，只看一个方向的变化。',
  sources: <AssistantSource>[],
  model: 'fake',
  skillId: 'feynman',
  courseId: 'course-1',
  learning: LearningContent(
    skillId: 'feynman',
    title: '弄懂偏导数',
    instruction: '用自己的话回答。',
    questions: <LearningQuizQuestion>[],
    feynman: FeynmanGuide(concept: '偏导数', checks: <String>['为什么要固定其他变量？']),
  ),
);

void main() {
  test('来源引用只接受 material chunk，并生成正确复习卡请求', () {
    expect(learningChunkIdFromRef('material:chunk-1'), 'chunk-1');
    expect(learningChunkIdFromRef('material:'), isNull);
    expect(learningChunkIdFromRef('notice:n1'), isNull);
    final draft = ReviewCardDraft.fromQuiz(
      courseId: 'course-1',
      question: _question(),
      source: _source(),
    );
    final json = draft.toJson();
    expect(json['source_id'], 'chunk-1');
    expect(json['source_type'], 'material_chunk');
    expect(json['status'], 'confirmed');
    expect(json['page_start'], 1);
    expect(json.containsKey('explanation'), isFalse);
  });

  testWidgets('题卡翻答案后可保存，成功状态阻止重复提交', (tester) async {
    final repository = FakeLearningRepository();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          learningSkillRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: LearningQuizCard(
              question: _question(),
              courseId: 'course-1',
              source: _source(),
            ),
          ),
        ),
      ),
    );
    expect(find.text('固定其他变量后对一个变量求变化率。'), findsNothing);
    await tester.tap(find.text('查看答案'));
    await tester.pumpAndSettle();
    expect(find.text('固定其他变量后对一个变量求变化率。'), findsOneWidget);
    await tester.tap(find.text('加入复习卡'));
    await tester.pumpAndSettle();
    expect(find.text('已加入复习卡'), findsOneWidget);
    expect(repository.saveCalls, 1);
    await tester.tap(find.text('已加入复习卡'));
    await tester.pumpAndSettle();
    expect(repository.saveCalls, 1);
  });

  testWidgets('自测可直接生成；费曼追问使用独立输入并携带历史', (tester) async {
    final repository = FakeLearningRepository();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          learningSkillRepositoryProvider.overrideWithValue(repository),
          coursesProvider.overrideWith(
            (ref) async => const <Course>[
              Course(
                id: 'course-1',
                name: '高等数学',
                shortName: '高数',
                teacher: '',
                room: '',
                colorIndex: 0,
              ),
            ],
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: LearningSkillsPanel(initialCourseId: 'course-1'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('learning-generate')));
    await tester.pumpAndSettle();
    expect(repository.requests.single['question_count'], 3);
    expect(repository.requests.single['question'], contains('自测题'));

    await tester.tap(
      find.byKey(const ValueKey<String>('learning-skill-feynman')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('learning-topic')),
      '偏导数',
    );
    await tester.tap(find.byKey(const ValueKey<String>('learning-generate')));
    await tester.pumpAndSettle();
    expect(repository.requests.last['skill_id'], 'feynman');

    await tester.enterText(
      find.byKey(const ValueKey<String>('feynman-follow-up')),
      '因为其他变量要保持不变。',
    );
    await tester.tap(find.byKey(const ValueKey<String>('feynman-send')));
    await tester.pumpAndSettle();
    final followUp = repository.requests.last;
    expect(followUp['question'], '因为其他变量要保持不变。');
    expect((followUp['history'] as List).length, 2);
  });
}
