/// 协议版本解析与录音临时文件清理测试。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:xuewei_mobile/domain/legal.dart';
import 'package:xuewei_mobile/core/recording_temp_files.dart';

/// 仅提供临时目录的 PathProvider 测试实现。
class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.directory);

  final Directory directory;

  @override
  Future<String?> getTemporaryPath() async => directory.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('法律文档解析保留章节和版本，缺失列表按空处理', () {
    final document = LegalDocument.fromJson(<String, dynamic>{
      'document_type': 'privacy',
      'title': '隐私政策',
      'version': 'v1',
      'sections': <dynamic>[
        <String, dynamic>{
          'heading': '收集信息',
          'paragraphs': <dynamic>['录音'],
          'bullets': <dynamic>['邮箱'],
        },
        <String, dynamic>{'heading': '其他'},
      ],
    });

    expect(document.sections, hasLength(2));
    expect(document.sections.first.paragraphs.single, '录音');
    expect(document.sections.first.bullets.single, '邮箱');
    expect(document.sections.last.paragraphs, isEmpty);
  });

  test('协议状态需要两份最新版本都确认', () {
    final status = LegalStatus.fromJson(<String, dynamic>{
      'required_versions': <String, dynamic>{
        'terms': 'terms-v2',
        'privacy': 'privacy-v2',
      },
      'accepted': <String, dynamic>{'terms': true, 'privacy': false},
      'needs_acceptance': true,
      'latest_age_group': 'adult',
    });

    expect(status.versionFor('terms'), 'terms-v2');
    expect(status.needsAcceptance, isTrue);
    expect(status.latestAgeGroup, 'adult');
  });

  test('临时录音只清理超过 24 小时的 xuewei 音频', () async {
    final directory = await Directory.systemTemp.createTemp(
      'xuewei-legal-test',
    );
    final oldFile = File('${directory.path}/xuewei-old.wav')
      ..writeAsStringSync('old');
    final newFile = File('${directory.path}/xuewei-new.wav')
      ..writeAsStringSync('new');
    final unrelated = File('${directory.path}/other.wav')
      ..writeAsStringSync('keep');
    final oldTime = DateTime.now().subtract(const Duration(hours: 25));
    oldFile.setLastModifiedSync(oldTime);

    final original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(directory);
    addTearDown(() async {
      PathProviderPlatform.instance = original;
      if (await directory.exists()) await directory.delete(recursive: true);
    });

    await cleanupExpiredRecordingTempFiles();

    expect(await oldFile.exists(), isFalse);
    expect(await newFile.exists(), isTrue);
    expect(await unrelated.exists(), isTrue);

    await deleteLocalRecordingTempFile(newFile.path);
    expect(await newFile.exists(), isFalse);
  });
}
