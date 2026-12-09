/// 录音临时文件的清理工具。
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 删除本次录音的本地临时文件；仅在上传成功后调用。
Future<void> deleteLocalRecordingTempFile(String path) async {
  try {
    final file = File(path);
    if (await file.exists()) await file.delete();
  } on Object {
    // 删除失败留给 24 小时清理，不影响已成功的上传结果。
  }
}

/// 删除指定录音相关的本地临时 WAV；文件不存在时视为成功。
///
/// 同时覆盖播放下载文件与停止后上传失败保留的本地采集文件。
Future<void> deleteRecordingTempAudio(String recordingId) async {
  try {
    final directory = await getTemporaryDirectory();
    final paths = <String>[
      '${directory.path}/xuewei-$recordingId.wav',
      '${directory.path}/xuewei-$recordingId-recording.wav',
    ];
    for (final path in paths) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  } on Object {
    // 临时文件清理失败不影响删除远端录音的主流程。
  }
}

/// 尽力清理超过 24 小时的录音临时文件，不删除仍在使用的新文件。
///
/// 同时覆盖 xuewei-*.wav 与历史 xuewei-*.audio；任何单项失败都继续处理其余文件。
Future<void> cleanupExpiredRecordingTempFiles() async {
  try {
    final directory = await getTemporaryDirectory();
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.isEmpty
          ? ''
          : entity.uri.pathSegments.last;
      if (!name.startsWith('xuewei-') ||
          (!name.endsWith('.wav') && !name.endsWith('.audio'))) {
        continue;
      }
      try {
        final modified = await entity.lastModified();
        if (modified.isBefore(cutoff)) await entity.delete();
      } on Object {
        // 某个文件被系统占用或已消失时跳过即可。
      }
    }
  } on Object {
    // 临时目录不可用时不影响录音页销毁。
  }
}
