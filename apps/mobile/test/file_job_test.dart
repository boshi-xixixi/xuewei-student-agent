/// 文件任务模型、页码校验与结果页交互测试。
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/providers.dart';
import 'package:xuewei_mobile/domain/file_tool.dart';
import 'package:xuewei_mobile/features/files/file_job_page.dart';
import 'package:xuewei_mobile/features/files/file_tool_upload_page.dart';
import 'package:xuewei_mobile/data/remote/http_file_tool_repository.dart';

/// 内存文件仓库，只记录调用，不实际上传或下载。
class _FakeFileToolRepository implements FileToolRepository {
  _FakeFileToolRepository(this.job);

  FileJob job;
  int pollCount = 0;
  String? importedCourseId;
  FileOperation? createdOperation;
  String? createdPages;

  @override
  Future<FileJob> createJob({
    required FileOperation operation,
    required List<String> filePaths,
    String? pages,
    String? clientJobId,
  }) async {
    createdOperation = operation;
    createdPages = pages;
    return job;
  }

  @override
  Future<FileJob> getJob(String id) async {
    pollCount++;
    return job;
  }

  @override
  Future<List<FileJob>> listRecentJobs({int limit = 10}) async => <FileJob>[
    job,
  ];

  @override
  Future<String> downloadResult(FileJob job) async => '/tmp/result.pdf';

  @override
  Future<void> importToCourse({
    required FileJob job,
    required String courseId,
  }) async {
    importedCourseId = courseId;
  }
}

/// 构造测试任务。
FileJob _job(FileJobStatus status) => FileJob(
  id: 'job-1',
  operation: FileOperation.pdfSplit,
  status: status,
  pageCount: 3,
  createdAt: DateTime(2026, 12, 7),
  resultName: '第三章_节选.pdf',
  resultContentType: 'application/pdf',
);

void main() {
  test('任务 JSON 保留结果名称、页数和失败原因，未知状态按处理中处理', () {
    final job = FileJob.fromJson(<String, dynamic>{
      'id': 'j1',
      'operation': 'pdf_split',
      'status': 'failed',
      'page_count': 0,
      'created_at': '2026-12-07T10:00:00Z',
      'error_message': '页码超出范围',
    });
    expect(job.status, FileJobStatus.failed);
    expect(job.errorMessage, '页码超出范围');

    final unknown = FileJob.fromJson(<String, dynamic>{
      'id': 'j2',
      'operation': 'image_to_pdf',
      'status': 'future_status',
      'created_at': '2026-12-07T10:00:00Z',
    });
    expect(unknown.status, FileJobStatus.processing);
    expect(unknown.status.isRunning, isTrue);
  });

  testWidgets('成功任务显示结果名并可加入当前课程资料', (tester) async {
    final repository = _FakeFileToolRepository(_job(FileJobStatus.succeeded));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fileToolRepositoryProvider.overrideWithValue(repository),
          materialsProvider('course-1').overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          home: FileJobPage(
            jobId: 'job-1',
            initialOperation: FileOperation.pdfSplit,
            courseId: 'course-1',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('文件处理好了'), findsOneWidget);
    expect(find.text('第三章_节选.pdf'), findsOneWidget);
    expect(find.text('加入当前课程资料'), findsOneWidget);

    await tester.tap(find.text('加入当前课程资料'));
    await tester.pump();
    expect(repository.importedCourseId, 'course-1');
    expect(find.text('已加入课程资料'), findsOneWidget);
  });

  testWidgets('失败任务显示后端错误原因并提供重新查询', (tester) async {
    final failed = FileJob(
      id: 'job-2',
      operation: FileOperation.pdfMerge,
      status: FileJobStatus.failed,
      pageCount: 0,
      createdAt: DateTime(2026, 12, 7),
      errorMessage: '加密 PDF 无法处理，请先解除密码',
    );
    final repository = _FakeFileToolRepository(failed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fileToolRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(home: FileJobPage(jobId: 'job-2')),
      ),
    );
    await tester.pump();

    expect(find.text('这次没有处理成功'), findsOneWidget);
    expect(find.text('加密 PDF 无法处理，请先解除密码'), findsOneWidget);
    expect(find.text('重新查询'), findsOneWidget);
  });

  testWidgets('拆分上传页展示页码输入和格式说明', (tester) async {
    final repository = _FakeFileToolRepository(_job(FileJobStatus.queued));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fileToolRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(
          home: FileToolUploadPage(operation: FileOperation.pdfSplit),
        ),
      ),
    );

    expect(find.text('要提取的页码'), findsOneWidget);
    expect(find.text('例如 1-3,5,8-10'), findsOneWidget);
    expect(find.text('开始处理'), findsOneWidget);
  });
}
