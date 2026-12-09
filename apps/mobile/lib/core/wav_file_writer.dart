/// 轻量 WAV 文件写入器。
///
/// 录音采集使用 16kHz、16bit、单声道 PCM；停止时回填 RIFF 长度，
/// 让同一份本地音频既能上传课后转写，也能直接播放和校对。
library;

import 'dart:io';
import 'dart:typed_data';

/// 追加 PCM 数据并在结束时生成标准 WAV 头
class WavFileWriter {
  WavFileWriter(this.path, {this.sampleRate = 16000, this.channels = 1});

  /// 本地 WAV 完整路径
  final String path;

  /// 采样率，实时 ASR 固定为 16000
  final int sampleRate;

  /// 声道数，课堂录音使用单声道
  final int channels;

  RandomAccessFile? _file;
  int _dataBytes = 0;
  bool _closed = false;

  /// 先写入占位的 44 字节 WAV 头
  Future<void> open() async {
    final file = await File(path).open(mode: FileMode.write);
    _file = file;
    await file.writeFrom(Uint8List(_headerSize));
  }

  /// 追加一帧 PCM；文件已关闭时忽略迟到的音频帧
  Future<void> writeBytes(List<int> bytes) async {
    final file = _file;
    if (file == null || _closed || bytes.isEmpty) return;
    await file.writeFrom(bytes);
    _dataBytes += bytes.length;
  }

  /// 回填长度并关闭文件，返回实际 PCM 字节数
  Future<int> close() async {
    final file = _file;
    if (file == null || _closed) return _dataBytes;
    _closed = true;
    final header = _buildHeader(_dataBytes);
    await file.setPosition(0);
    await file.writeFrom(header);
    await file.flush();
    await file.close();
    _file = null;
    return _dataBytes;
  }

  /// 异常中止时关闭句柄；保留已写文件由调用方决定是否删除
  Future<void> discard() async {
    _closed = true;
    await _file?.close();
    _file = null;
  }

  static const int _headerSize = 44;
  static const int _bitsPerSample = 16;

  /// 构造 RIFF/WAVE 头，所有整数均使用小端序
  Uint8List _buildHeader(int dataBytes) {
    final bytes = ByteData(_headerSize);
    void ascii(int offset, String value) {
      for (var i = 0; i < value.length; i++) {
        bytes.setUint8(offset + i, value.codeUnitAt(i));
      }
    }

    final blockAlign = channels * _bitsPerSample ~/ 8;
    final byteRate = sampleRate * blockAlign;
    ascii(0, 'RIFF');
    bytes.setUint32(4, 36 + dataBytes, Endian.little);
    ascii(8, 'WAVE');
    ascii(12, 'fmt ');
    bytes.setUint32(16, 16, Endian.little);
    bytes.setUint16(20, 1, Endian.little);
    bytes.setUint16(22, channels, Endian.little);
    bytes.setUint32(24, sampleRate, Endian.little);
    bytes.setUint32(28, byteRate, Endian.little);
    bytes.setUint16(32, blockAlign, Endian.little);
    bytes.setUint16(34, _bitsPerSample, Endian.little);
    ascii(36, 'data');
    bytes.setUint32(40, dataBytes, Endian.little);
    return bytes.buffer.asUint8List();
  }
}
