import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

class SpeechException implements Exception {
  const SpeechException(this.message);
  final String message;
}

class SpeechInput {
  static const _channel = MethodChannel('shike/speech');
  static const _sampleRate = 16000;
  static const _bytesPerSecond = _sampleRate * 2;
  int _serial = 0;
  bool _busy = false;
  bool _recording = false;

  Future<T?> _invoke<T>(String method) async {
    if (_busy) throw const SpeechException('正在处理录音，请稍后重试。');
    _busy = true;
    _recording = false;
    final serial = ++_serial;
    try {
      final result = await _channel
          .invokeMethod<T>(method)
          .timeout(const Duration(seconds: 5));
      if (serial != _serial) throw const SpeechException('已取消语音输入。');
      _recording = method == 'start';
      return result;
    } on PlatformException catch (error) {
      throw SpeechException(error.message ?? '语音输入失败，请重试。');
    } on MissingPluginException {
      throw const SpeechException('当前环境不支持语音输入。');
    } on TimeoutException {
      if (serial == _serial) unawaited(cancel());
      throw const SpeechException('麦克风响应超时，请重试或改用文字输入。');
    } finally {
      if (serial == _serial) _busy = false;
    }
  }

  Future<void> start() async {
    if (_recording) throw const SpeechException('正在录音。');
    await _invoke<void>('start');
  }

  Future<Uint8List> stop() async {
    if (!_recording) throw const SpeechException('请先开始录音。');
    final pcm = await _invoke<Uint8List>('stop');
    if (pcm == null || pcm.length < _bytesPerSecond ~/ 3) {
      throw const SpeechException('录音时间太短，请再说一次。');
    }
    if (pcm.length.isOdd || pcm.length > _bytesPerSecond * 30) {
      throw const SpeechException('录音数据异常，请重新录音。');
    }
    // Reject near-silence before sending a clip to the recognition service.
    final samples = ByteData.sublistView(pcm);
    for (var i = 0; i < pcm.length; i += 2) {
      if (samples.getInt16(i, Endian.little).abs() >= 164) return _wave(pcm);
    }
    throw const SpeechException('没有听清，请靠近麦克风再说一次。');
  }

  // Windows supplies raw mono PCM16. Build one standard RIFF/WAVE payload in
  // memory, including only the bytes actually recorded.
  Uint8List _wave(Uint8List pcm) {
    final wav = Uint8List(44 + pcm.length);
    wav.setAll(0, 'RIFF'.codeUnits);
    wav.setAll(8, 'WAVEfmt '.codeUnits);
    wav.setAll(36, 'data'.codeUnits);
    ByteData.sublistView(wav)
      ..setUint32(4, wav.length - 8, Endian.little)
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, _sampleRate, Endian.little)
      ..setUint32(28, _bytesPerSecond, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little)
      ..setUint32(40, pcm.length, Endian.little);
    wav.setAll(44, pcm);
    return wav;
  }

  Future<void> cancel() async {
    _serial++;
    _recording = false;
    _busy = false;
    try {
      await _channel.invokeMethod<void>('cancel');
    } on Exception {
      // The native channel may already be gone during window teardown.
    }
  }
}
