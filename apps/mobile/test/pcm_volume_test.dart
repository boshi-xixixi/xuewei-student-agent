/// PCM 音量计算测试：保证静音、正常语音和大音量的映射稳定。
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xuewei_mobile/core/pcm_volume.dart';

void main() {
  test('全零 PCM 返回静音', () {
    final bytes = Uint8List(3200);
    expect(pcm16Volume(bytes), 0);
  });

  test('正弦波音量大于低振幅信号，且结果限制在 0..1', () {
    Uint8List sine(double amplitude) {
      final data = ByteData(1600);
      for (var i = 0; i < 800; i++) {
        final value = (amplitude * 32767).round();
        data.setInt16(i * 2, i.isEven ? value : -value, Endian.little);
      }
      return data.buffer.asUint8List();
    }

    final quiet = pcm16Volume(sine(0.01));
    final loud = pcm16Volume(sine(0.8));

    expect(quiet, greaterThan(0));
    expect(loud, greaterThan(quiet));
    expect(loud, lessThanOrEqualTo(1));
  });

  test('不足一个采样点的字节按静音处理', () {
    expect(pcm16Volume(<int>[0]), 0);
    expect(pcm16Volume(<int>[]), 0);
  });
}
