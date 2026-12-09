import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/wav_file_writer.dart';

/// WAV 写入器测试：确保上传的音频头、长度和 PCM 数据可被标准解码器识别。
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('xuewei_wav_test');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('写入 PCM 后生成 44 字节头并回填 RIFF 长度', () async {
    final path = '${tempDir.path}/sample.wav';
    final writer = WavFileWriter(path);
    await writer.open();
    final pcm = Uint8List.fromList(<int>[0, 0, 1, 0, 2, 0, 3, 0]);
    await writer.writeBytes(pcm);
    final dataBytes = await writer.close();

    expect(dataBytes, pcm.length);
    final bytes = await File(path).readAsBytes();
    expect(bytes.length, 44 + pcm.length);
    expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
    expect(
      ByteData.sublistView(bytes, 4).getUint32(0, Endian.little),
      36 + pcm.length,
    );
    expect(
      ByteData.sublistView(bytes, 40).getUint32(0, Endian.little),
      pcm.length,
    );
    expect(bytes.sublist(44), pcm);
  });
}
