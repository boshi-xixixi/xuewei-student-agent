/// PCM 音量计算工具。
library;

import 'dart:math' as math;

/// 将 16kHz、16bit、单声道 PCM 数据换算成 0..1 的音量。
///
/// 采用 RMS 后转 dBFS，并把 -50dBFS 以下视为静音、-15dBFS 以上视为满音量。
/// 这样普通说话声能让波形明显起伏，又不会因为轻微底噪一直跳动。
double pcm16Volume(List<int> bytes) {
  if (bytes.length < 2) return 0;

  var energy = 0.0;
  var sampleCount = 0;
  for (var offset = 0; offset + 1 < bytes.length; offset += 2) {
    final low = bytes[offset] & 0xFF;
    final high = bytes[offset + 1] & 0xFF;
    var sample = low | (high << 8);
    if (sample >= 0x8000) sample -= 0x10000;

    final normalized = sample / 32768.0;
    energy += normalized * normalized;
    sampleCount++;
  }

  if (sampleCount == 0) return 0;
  final rms = math.sqrt(energy / sampleCount);
  if (rms <= 0.00001) return 0;

  final dbfs = 20 * (math.log(rms) / math.ln10);
  return ((dbfs + 50) / 35).clamp(0.0, 1.0).toDouble();
}
