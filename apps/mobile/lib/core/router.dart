/// 学委 · 路由
///
/// 单一入口「今日」，其余能力全部收进二级页。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'providers.dart';
import 'icons.dart';
import 'widgets/cards.dart';
import 'widgets/page_scaffold.dart';
import '../features/assistant/assistant_page.dart';
import '../features/assistant/assistant_home_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/register_page.dart';
import '../features/courses/courses_page.dart';
import '../features/courses/course_detail_page.dart';
import '../features/courses/course_qa_page.dart';
import '../features/courses/material_preview_page.dart';
import '../domain/material.dart';
import '../domain/file_tool.dart';
import '../domain/models.dart';
import '../features/home/home_shell.dart';
import '../features/home/lazy_branch_container.dart';
import '../features/exams/exams_page.dart';
import '../features/focus/focus_page.dart';
import '../features/files/file_job_page.dart';
import '../features/files/file_tool_upload_page.dart';
import '../features/files/file_tools_page.dart';
import '../features/grades/grades_page.dart';
import '../features/legal/legal_consent_page.dart';
import '../features/legal/legal_document_page.dart';
import '../features/minutes/minutes_detail_page.dart';
import '../features/minutes/minutes_list_page.dart';
import '../features/notice/notice_detail_page.dart';
import '../features/notice/notice_page.dart';
import '../features/profile/learning_memory_page.dart';
import '../features/profile/profile_page.dart';
import '../features/profile/question_book_page.dart';
import '../features/profile/question_editor_page.dart';
import '../features/profile/visual_experiment_page.dart';
import '../features/profile/weekly_review_page.dart';
import '../domain/question_book.dart';
import '../features/record/record_page.dart';
import '../features/review/review_page.dart';
import '../features/study/tonight_plan_page.dart';
import '../features/timetable/timetable_import_page.dart';
import '../features/todos/todos_page.dart';
import '../features/todos/subtasks_page.dart';
import '../domain/legal.dart';

/// 路由表
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authStateProvider, (_, _) => refresh.value++);
  ref.listen(legalGateProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/assistant',
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn = ref.read(authStateProvider);
      final location = state.matchedLocation;
      final atLogin = location == '/login';
      final atRegister = location == '/register';
      final atConsent = location == '/legal/consent';
      final isDocument = location.startsWith('/legal/documents/');
      final isPublicAuth = atLogin || atRegister;
      if (!signedIn && !isPublicAuth && !isDocument) return '/login';
      if (signedIn && isPublicAuth) return '/assistant';

      // 公开协议页始终可访问；其余已登录页面先经过法律状态门禁。
      if (signedIn && !isDocument) {
        final gate = ref.read(legalGateProvider);
        if (gate == null) {
          Future<void>.microtask(
            () => ref.read(legalGateProvider.notifier).check(),
          );
          return atConsent ? null : '/legal/consent';
        }
        if (gate.isLoading) return atConsent ? null : '/legal/consent';
        if (gate.hasError) return atConsent ? null : '/legal/consent';
        final needsAcceptance = gate.value?.needsAcceptance ?? true;
        if (needsAcceptance) return atConsent ? null : '/legal/consent';
        if (atConsent) return '/assistant';
      }
      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) =>
            LoginPage(initialEmail: state.uri.queryParameters['email']),
      ),
      GoRoute(
        path: '/register',
        name: 'register',
        builder: (context, state) => const RegisterPage(),
      ),
      GoRoute(
        path: '/legal/consent',
        name: 'legalConsent',
        builder: (context, state) => const LegalGatePage(),
      ),
      GoRoute(
        path: '/legal/documents/:type',
        name: 'legalDocument',
        builder: (context, state) {
          final type = LegalDocumentTypeX.tryParse(
            state.pathParameters['type'],
          );
          if (type == null) {
            return const LegalDocumentPage(type: LegalDocumentType.terms);
          }
          return LegalDocumentPage(type: type);
        },
      ),

      // 主壳：底部 4 个 Tab，用 StatefulShellRoute 保持各 Tab 独立状态
      StatefulShellRoute(
        navigatorContainerBuilder: lazyBranchContainer,
        builder: (context, state, shell) => HomeShell(shell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/assistant',
                name: 'assistantHome',
                builder: (context, state) => const AssistantHomePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/courses',
                name: 'courses',
                builder: (context, state) => const CoursesPage(),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'import',
                    name: 'timetableImport',
                    builder: (context, state) => const TimetableImportPage(),
                  ),
                  GoRoute(
                    path: ':id',
                    name: 'courseDetail',
                    builder: (context, state) =>
                        CourseDetailPage(courseId: state.pathParameters['id']!),
                    routes: <RouteBase>[
                      GoRoute(
                        path: 'material',
                        name: 'materialPreview',
                        builder: (context, state) => MaterialPreviewPage(
                          material: state.extra! as CourseMaterial,
                        ),
                      ),
                      GoRoute(
                        path: 'qa',
                        name: 'courseQa',
                        builder: (context, state) => CourseQaPage(
                          courseId: state.pathParameters['id']!,
                          courseName:
                              state.uri.queryParameters['name'] ?? '这门课',
                        ),
                      ),
                      GoRoute(
                        path: 'exams',
                        name: 'courseExams',
                        builder: (context, state) =>
                            ExamsPage(courseId: state.pathParameters['id']),
                      ),
                      GoRoute(
                        path: 'grades',
                        name: 'courseGrades',
                        builder: (context, state) =>
                            GradesPage(courseId: state.pathParameters['id']),
                      ),
                      GoRoute(
                        path: 'review',
                        name: 'courseReview',
                        builder: (context, state) =>
                            ReviewPage(courseId: state.pathParameters['id']),
                      ),
                      GoRoute(
                        path: 'tools',
                        name: 'courseFileTools',
                        builder: (context, state) => FileToolsPage(
                          courseId: state.pathParameters['id'],
                          courseName: state.uri.queryParameters['name'],
                        ),
                        routes: <RouteBase>[
                          GoRoute(
                            path: 'new/:operation',
                            name: 'courseFileToolUpload',
                            builder: (context, state) => FileToolUploadPage(
                              operation: FileOperation.fromApi(
                                state.pathParameters['operation'] ?? '',
                              ),
                              courseId: state.pathParameters['id'],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              GoRoute(
                path: '/timetable',
                name: 'timetable',
                redirect: (context, state) => '/courses?view=week',
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/record',
                name: 'record',
                builder: (context, state) => const RecordPage(),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'minutes',
                    name: 'minutesList',
                    builder: (context, state) => const MinutesListPage(),
                    routes: <RouteBase>[
                      GoRoute(
                        path: ':id',
                        name: 'minutesDetail',
                        builder: (context, state) =>
                            MinutesDetailPage(id: state.pathParameters['id']!),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/todos',
                name: 'todosTab',
                builder: (context, state) =>
                    TodosPage(highlightDdlId: state.uri.queryParameters['ddl']),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/notice',
                name: 'notice',
                builder: (context, state) => const NoticePage(),
                routes: <RouteBase>[
                  GoRoute(
                    path: ':id',
                    name: 'noticeDetail',
                    builder: (context, state) =>
                        NoticeDetailPage(id: state.pathParameters['id']!),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),

      // 二级页（不在 Tab 内）
      GoRoute(
        path: '/profile',
        name: 'profile',
        builder: (context, state) => const ProfilePage(),
        routes: <RouteBase>[
          GoRoute(
            path: 'grades',
            name: 'grades',
            builder: (context, state) => const GradesPage(),
          ),
        ],
      ),
      GoRoute(
        path: '/visual-experiment',
        name: 'visualExperiment',
        builder: (context, state) => const VisualExperimentPage(),
      ),
      GoRoute(
        path: '/learning-memory',
        name: 'learningMemory',
        builder: (context, state) => const LearningMemoryPage(),
      ),
      GoRoute(
        path: '/weekly-review',
        name: 'weeklyReview',
        builder: (context, state) => WeeklyReviewPage(
          initialWeekStart: state.uri.queryParameters['week_start'],
        ),
      ),
      GoRoute(
        path: '/questions',
        name: 'questionBook',
        builder: (context, state) => const QuestionBookPage(),
        routes: <RouteBase>[
          GoRoute(
            path: 'capture',
            name: 'questionCapture',
            builder: (context, state) => QuestionEditorPage(
              initialType: state.uri.queryParameters['type'] ?? 'wrong',
            ),
          ),
          GoRoute(
            path: 'edit',
            name: 'questionEdit',
            builder: (context, state) => QuestionEditorPage(
              question: state.extra is QuestionItem
                  ? state.extra as QuestionItem
                  : null,
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/exams',
        name: 'exams',
        builder: (context, state) => const ExamsPage(),
      ),
      GoRoute(
        path: '/grades',
        name: 'gradesSummary',
        builder: (context, state) => const GradesPage(),
      ),
      GoRoute(
        path: '/todos/subtasks',
        name: 'ddlSubtasks',
        builder: (context, state) {
          final ddl = state.extra;
          if (ddl is! Ddl) {
            return const DetailScaffold(
              title: '拆分任务',
              body: EmptyState(
                icon: AppIcons.circleAlert,
                title: '待办信息缺失',
                description: '请从待办卡片重新进入。',
              ),
            );
          }
          return SubtasksPage(ddl: ddl);
        },
      ),
      GoRoute(
        path: '/study/tonight',
        name: 'tonightPlan',
        builder: (context, state) => const TonightPlanPage(),
      ),
      GoRoute(
        path: '/study/plans/:id',
        name: 'studyPlanDetail',
        builder: (context, state) =>
            StudyPlanPage(planId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/review',
        name: 'review',
        builder: (context, state) =>
            ReviewPage(courseId: state.uri.queryParameters['courseId']),
      ),
      GoRoute(
        path: '/focus',
        name: 'focus',
        builder: (context, state) => FocusPage(
          taskTitle: state.uri.queryParameters['task'],
          taskId: state.uri.queryParameters['ddl'],
          subtaskId: state.uri.queryParameters['subtask'],
          planItemId: state.uri.queryParameters['planItem'],
        ),
      ),
      GoRoute(
        path: '/file-tools',
        name: 'fileTools',
        builder: (context, state) => FileToolsPage(
          courseId: state.uri.queryParameters['courseId'],
          courseName: state.uri.queryParameters['courseName'],
        ),
        routes: <RouteBase>[
          GoRoute(
            path: 'new/:operation',
            name: 'fileToolUpload',
            builder: (context, state) => FileToolUploadPage(
              operation: FileOperation.fromApi(
                state.pathParameters['operation'] ?? '',
              ),
              courseId: state.uri.queryParameters['courseId'],
            ),
          ),
          GoRoute(
            path: 'jobs/:jobId',
            name: 'fileJob',
            builder: (context, state) => FileJobPage(
              jobId: state.pathParameters['jobId']!,
              initialOperation: FileOperation.fromApi(
                state.uri.queryParameters['operation'] ?? '',
              ),
              courseId: state.uri.queryParameters['courseId'],
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/today',
        name: 'today',
        redirect: (context, state) => '/assistant',
      ),
      GoRoute(
        path: '/assistant/chat',
        name: 'assistant',
        builder: (context, state) => AssistantPage(
          initialQuestion: state.uri.queryParameters['q'],
          initialCourseId: state.uri.queryParameters['courseId'],
        ),
      ),
    ],
  );
});
