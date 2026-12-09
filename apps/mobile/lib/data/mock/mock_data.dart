/// 学委 · Mock 数据
///
/// 全部为本地假数据，用于在后端就绪前把界面跑通。
/// 数据形状与后端表结构一致，替换实现时不需要改界面。
library;

import '../../domain/models.dart';

/// 构造 Mock 数据。`now` 传入当前时间，保证相对时间（还剩几小时）稳定。
class MockData {
  MockData({required DateTime now}) {
    _now = now;
  }

  late final DateTime _now;

  /// 今天（去掉时分秒）
  DateTime get today => DateTime(_now.year, _now.month, _now.day);

  /// 本周一
  DateTime get monday => today.subtract(Duration(days: today.weekday - 1));

  // ---------------------------------------------------------------- 用户

  User get user => const User(
    id: 'u_1',
    email: 'lishibo@edu.cn',
    nickname: '李世博',
    major: '计算机科学与技术',
    grade: '2024 级',
    dailyTranscribeLimitMin: 180,
    dailyNudgeLimit: 3,
  );

  // ---------------------------------------------------------------- 学期

  /// 学期开始日：本周一往前推 11 周，使今天落在第 12 教学周
  Semester get semester => Semester(
    id: 'sem_2026_fall',
    name: '2026-2027 学年第一学期',
    startDate: monday.subtract(const Duration(days: 11 * 7)),
    totalWeeks: 20,
    holidays: <DateTime>[
      DateTime(2027, 1, 1),
      DateTime(2027, 1, 2),
      DateTime(2027, 1, 3),
    ],
  );

  // ---------------------------------------------------------------- 课程

  List<Course> get courses => const <Course>[
    Course(
      id: 'c_math',
      name: '高等数学（下）',
      shortName: '高数',
      teacher: '张教授',
      room: 'A301',
      colorIndex: 0,
      credits: 5,
    ),
    Course(
      id: 'c_eng',
      name: '大学英语（三）',
      shortName: '英语',
      teacher: '李老师',
      room: 'B205',
      colorIndex: 1,
      credits: 3,
    ),
    Course(
      id: 'c_ds',
      name: '数据结构与算法',
      shortName: '数据结构',
      teacher: '王教授',
      room: 'C401',
      colorIndex: 2,
      credits: 4,
    ),
    Course(
      id: 'c_lin',
      name: '线性代数',
      shortName: '线代',
      teacher: '陈老师',
      room: 'A208',
      colorIndex: 3,
      credits: 3,
    ),
    Course(
      id: 'c_phy',
      name: '大学物理',
      shortName: '物理',
      teacher: '赵教授',
      room: 'D102',
      colorIndex: 4,
      credits: 4,
    ),
    Course(
      id: 'c_ide',
      name: '创新创业导论',
      shortName: '双创',
      teacher: '孙老师',
      room: 'E201',
      colorIndex: 5,
      credits: 2,
    ),
  ];

  /// 周课次。weekday: 1=周一 … 7=周日
  List<CourseSession> get sessions => const <CourseSession>[
    // 周一
    CourseSession(
      id: 's_1',
      courseId: 'c_math',
      weekday: 1,
      periodStart: 1,
      periodEnd: 2,
      startTime: '08:00',
      endTime: '09:40',
    ),
    CourseSession(
      id: 's_2',
      courseId: 'c_phy',
      weekday: 1,
      periodStart: 5,
      periodEnd: 6,
      startTime: '14:00',
      endTime: '15:40',
    ),
    // 周二
    CourseSession(
      id: 's_3',
      courseId: 'c_lin',
      weekday: 2,
      periodStart: 3,
      periodEnd: 4,
      startTime: '10:00',
      endTime: '11:40',
    ),
    CourseSession(
      id: 's_4',
      courseId: 'c_ds',
      weekday: 2,
      periodStart: 7,
      periodEnd: 8,
      startTime: '16:00',
      endTime: '17:40',
      weekType: WeekType.odd,
    ),
    // 周三
    CourseSession(
      id: 's_5',
      courseId: 'c_eng',
      weekday: 3,
      periodStart: 1,
      periodEnd: 2,
      startTime: '08:00',
      endTime: '09:40',
    ),
    CourseSession(
      id: 's_6',
      courseId: 'c_math',
      weekday: 3,
      periodStart: 5,
      periodEnd: 6,
      startTime: '14:00',
      endTime: '15:40',
      weekType: WeekType.even,
    ),
    // 周四
    CourseSession(
      id: 's_7',
      courseId: 'c_math',
      weekday: 4,
      periodStart: 1,
      periodEnd: 2,
      startTime: '08:00',
      endTime: '09:40',
    ),
    CourseSession(
      id: 's_8',
      courseId: 'c_eng',
      weekday: 4,
      periodStart: 3,
      periodEnd: 4,
      startTime: '10:00',
      endTime: '11:40',
    ),
    CourseSession(
      id: 's_9',
      courseId: 'c_ds',
      weekday: 4,
      periodStart: 5,
      periodEnd: 6,
      startTime: '14:00',
      endTime: '15:40',
    ),
    // 周五
    CourseSession(
      id: 's_10',
      courseId: 'c_phy',
      weekday: 5,
      periodStart: 3,
      periodEnd: 4,
      startTime: '10:00',
      endTime: '11:40',
    ),
    CourseSession(
      id: 's_11',
      courseId: 'c_ide',
      weekday: 5,
      periodStart: 7,
      periodEnd: 8,
      startTime: '16:00',
      endTime: '17:40',
    ),
  ];

  // ---------------------------------------------------------------- 待办

  List<Ddl> get ddls => <Ddl>[
    Ddl(
      id: 'd_1',
      title: '高数作业 · 第 8 章习题 1-10',
      dueAt: DateTime(today.year, today.month, today.day, 23, 59),
      courseId: 'c_math',
      priority: DdlPriority.hard,
      detail: '第 8 章习题 1-10 题，拍照上传到学习通',
      source: DdlSource.notice,
      sourceRef: 'notice:nt_1',
    ),
    Ddl(
      id: 'd_2',
      title: '英语听力练习 · Unit 7',
      dueAt: DateTime(today.year, today.month, today.day + 1, 18),
      courseId: 'c_eng',
      priority: DdlPriority.soft,
      detail: '完成课后听力，订正错题',
      source: DdlSource.manual,
    ),
    Ddl(
      id: 'd_3',
      title: '数据结构实验报告 · 二叉树',
      dueAt: DateTime(today.year, today.month, today.day + 2, 12),
      courseId: 'c_ds',
      priority: DdlPriority.hard,
      detail: '含实验代码与运行截图',
      source: DdlSource.minutes,
    ),
    Ddl(
      id: 'd_4',
      title: '线性代数作业 · 特征值',
      dueAt: DateTime(today.year, today.month, today.day + 4, 23, 59),
      courseId: 'c_lin',
      priority: DdlPriority.soft,
      source: DdlSource.manual,
    ),
    Ddl(
      id: 'd_5',
      title: '物理实验报告 · 光的干涉',
      dueAt: DateTime(today.year, today.month, today.day + 6, 23, 59),
      courseId: 'c_phy',
      priority: DdlPriority.hard,
      source: DdlSource.manual,
    ),
  ];

  // ---------------------------------------------------------------- 提醒

  List<ProactiveNudge> get nudges => <ProactiveNudge>[
    ProactiveNudge(
      id: 'n_1',
      kind: NudgeKind.ddlWarn,
      createdAt: _now.subtract(const Duration(hours: 2)),
      text: '高等数学作业今晚 23:59 截止，建议 20:00 前开始，留出检查时间。',
      highlights: const <String>['23:59', '20:00'],
      relatedDdlId: 'd_1',
      relatedCourseId: 'c_math',
    ),
    ProactiveNudge(
      id: 'n_2',
      kind: NudgeKind.minutesReady,
      createdAt: _now.subtract(const Duration(hours: 1)),
      text: '上午那节英语的纪要整理好了，老师强调了三处会考的地方。',
      highlights: const <String>['三处会考'],
      relatedCourseId: 'c_eng',
    ),
  ];

  // ---------------------------------------------------------------- 纪要

  List<Minutes> get minutesList => <Minutes>[
    Minutes(
      id: 'm_1',
      courseId: 'c_eng',
      recordedAt: DateTime(today.year, today.month, today.day, 10, 0),
      durationSec: 100 * 60,
      topic: 'Unit 7 · 学术写作中的论证结构',
      keyPoints: const <String>[
        '论证三要素：主张（claim）、依据（evidence）、推理（warrant）',
        '常见逻辑谬误：滑坡、稻草人、虚假两难',
        '段落主题句要放在段首，便于读者抓住重点',
      ],
      emphasis: const <EmphasisPoint>[
        EmphasisPoint(text: '论证三要素是期末必考内容', quote: '这个要考，论证三要素一定要记住'),
        EmphasisPoint(
          text: '写作作业要求 300 词以上，引用至少两处文献',
          quote: '写作作业三百词以上，至少引用两篇文献',
        ),
      ],
      todos: <MinutesTodo>[
        MinutesTodo(
          text: '完成 Unit 7 写作作业（300 词）',
          quote: '作业下周三之前交，不要迟交',
          dueAt: DateTime(today.year, today.month, today.day + 6, 23, 59),
        ),
      ],
      keywords: const <String>['论证结构', 'claim', 'evidence', '逻辑谬误', '学术写作'],
      transcript: const <TranscriptSegment>[
        TranscriptSegment(
          startMs: 620000,
          endMs: 645000,
          text: '今天我们讲 Unit 7，学术写作里的论证结构。这个要考，论证三要素一定要记住。',
          emphasis: <String>['这个要考'],
        ),
        TranscriptSegment(
          startMs: 705000,
          endMs: 728000,
          text: '论证三要素是主张、依据和推理。缺了任何一个，论证就不成立。',
        ),
        TranscriptSegment(
          startMs: 812000,
          endMs: 836000,
          text: '常见的逻辑谬误有滑坡、稻草人、虚假两难，大家做题的时候要能认出来。',
        ),
        TranscriptSegment(
          startMs: 920000,
          endMs: 946000,
          text: '作业下周三之前交，不要迟交。写作作业三百词以上，至少引用两篇文献。',
          emphasis: <String>['下周三之前交'],
        ),
      ],
    ),
    Minutes(
      id: 'm_2',
      courseId: 'c_math',
      recordedAt: DateTime(today.year, today.month, today.day, 8, 0),
      durationSec: 100 * 60,
      topic: '第 8 章 · 多元函数微分学',
      keyPoints: const <String>[
        '偏导数的定义与几何意义',
        '全微分的充分条件：偏导数连续',
        '链式法则在复合函数求导中的应用',
      ],
      emphasis: const <EmphasisPoint>[
        EmphasisPoint(
          text: '全微分存在的充分条件是偏导数连续，不是偏导数存在',
          quote: '注意，偏导数存在推不出全微分存在，要连续才行',
        ),
      ],
      todos: <MinutesTodo>[
        MinutesTodo(
          text: '完成第 8 章习题 1-10 题',
          quote: '习题一到十题，今天晚上之前交',
          dueAt: DateTime(today.year, today.month, today.day, 23, 59),
        ),
      ],
      keywords: const <String>['偏导数', '全微分', '链式法则', '多元函数'],
      transcript: const <TranscriptSegment>[
        TranscriptSegment(
          startMs: 540000,
          endMs: 566000,
          text: '这节课我们讲多元函数微分学。先看偏导数的定义。',
        ),
        TranscriptSegment(
          startMs: 780000,
          endMs: 812000,
          text: '注意，偏导数存在推不出全微分存在，要连续才行。这个公式很重要，期末考试会用到。',
          emphasis: <String>['这个公式很重要'],
        ),
      ],
    ),
    Minutes(
      id: 'm_3',
      courseId: 'c_ds',
      recordedAt: DateTime(today.year, today.month, today.day - 2, 14, 0),
      durationSec: 100 * 60,
      topic: '二叉树的遍历与线索化',
      keyPoints: const <String>[
        '前序、中序、后序遍历的递归与非递归实现',
        '线索二叉树的构造与遍历',
        '层序遍历需要借助队列',
      ],
      emphasis: const <EmphasisPoint>[
        EmphasisPoint(
          text: '中序线索化后可以不用栈完成遍历',
          quote: '线索化之后，中序遍历就不用栈了，这是它最大的价值',
        ),
      ],
      todos: <MinutesTodo>[
        MinutesTodo(
          text: '实现二叉树的线索化并写出实验报告',
          quote: '实验报告周五之前交',
          dueAt: DateTime(today.year, today.month, today.day + 2, 12),
        ),
      ],
      keywords: const <String>['二叉树', '遍历', '线索化', '队列'],
    ),
  ];

  // ---------------------------------------------------------------- 通知

  List<Notice> get notices => <Notice>[
    Notice(
      id: 'nt_1',
      source: '微信群 · 高等数学课程通知',
      rawText:
          '【作业通知】各位同学，第 8 章习题 1 到 10 题今天晚上 23:59 之前提交到学习通，'
          '逾期不再接收。提交前请自行检查拍照是否清晰。',
      parsedAt: _now.subtract(const Duration(hours: 3)),
      fields: const <NoticeField>[
        NoticeField(
          kind: NoticeFieldKind.deadline,
          value: '今天 23:59',
          quote: '今天晚上 23:59 之前提交到学习通',
          selected: true,
        ),
        NoticeField(
          kind: NoticeFieldKind.action,
          value: '完成第 8 章习题 1-10 题，提交到学习通',
          quote: '第 8 章习题 1 到 10 题……提交到学习通',
          selected: true,
        ),
        NoticeField(
          kind: NoticeFieldKind.materials,
          value: null,
          quote: null,
          selected: false,
        ),
        NoticeField(
          kind: NoticeFieldKind.conflict,
          value: '无冲突',
          quote: null,
          selected: true,
        ),
        NoticeField(
          kind: NoticeFieldKind.evidence,
          value: '第 8 章习题 1 到 10 题今天晚上 23:59 之前提交到学习通，逾期不再接收',
          quote: null,
          selected: true,
        ),
      ],
    ),
    Notice(
      id: 'nt_2',
      source: '学习通 · 数据结构课程公告',
      rawText:
          '【调课通知】原定本周四 14:00 的数据结构实验课改到周五 16:00，'
          '地点不变，仍在 C401。请同学们提前做好准备。',
      parsedAt: _now.subtract(const Duration(days: 1)),
      confirmedAt: _now.subtract(const Duration(hours: 20)),
      fields: const <NoticeField>[
        NoticeField(
          kind: NoticeFieldKind.deadline,
          value: null,
          quote: null,
          selected: false,
        ),
        NoticeField(
          kind: NoticeFieldKind.action,
          value: '数据结构实验课改到周五 16:00，地点 C401',
          quote: '原定本周四 14:00 的数据结构实验课改到周五 16:00',
          selected: true,
        ),
        NoticeField(
          kind: NoticeFieldKind.materials,
          value: null,
          quote: null,
          selected: false,
        ),
        NoticeField(
          kind: NoticeFieldKind.conflict,
          value: '与创新创业导论（周五 16:00）冲突',
          quote: null,
          selected: true,
        ),
        NoticeField(
          kind: NoticeFieldKind.evidence,
          value: '原定本周四 14:00 的数据结构实验课改到周五 16:00，地点不变，仍在 C401',
          quote: null,
          selected: true,
        ),
      ],
    ),
  ];

  // ---------------------------------------------------------------- 用量

  TranscribeUsage get usage =>
      const TranscribeUsage(usedMin: 100, limitMin: 180);
}
