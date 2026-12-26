import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shike/speech.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('shike/speech');
  final calls = <String>[];
  late SpeechInput input;
  late Future<Uint8List?> Function() record;
  final rejected = throwsA(isA<SpeechException>());

  Uint8List clip([int length = 32000]) {
    final bytes = Uint8List(length);
    ByteData.sublistView(bytes).setInt16(6, -3000, Endian.little);
    return bytes;
  }

  setUp(() {
    input = SpeechInput();
    calls.clear();
    record = () async => clip();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      expect(call.arguments, isNull);
      if (call.method == 'stop') return record();
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  test('单声道 16 kHz PCM16 封装为 WAV，保留小端原始数据', () async {
    final pcm = clip();
    record = () async => pcm;
    await input.start();
    final wav = await input.stop();
    expect(calls, ['start', 'stop']);
    expect(wav.length, pcm.length + 44);
    final header = ByteData.sublistView(wav);
    expect(String.fromCharCodes(wav, 0, 4), 'RIFF');
    expect(header.getUint32(4, Endian.little), wav.length - 8);
    expect(String.fromCharCodes(wav, 8, 16), 'WAVEfmt ');
    expect(header.getUint32(16, Endian.little), 16);
    expect(header.getUint16(20, Endian.little), 1);
    expect(header.getUint16(22, Endian.little), 1);
    expect(header.getUint32(24, Endian.little), 16000);
    expect(header.getUint32(28, Endian.little), 32000);
    expect(header.getUint16(32, Endian.little), 2);
    expect(header.getUint16(34, Endian.little), 16);
    expect(String.fromCharCodes(wav, 36, 40), 'data');
    expect(header.getUint32(40, Endian.little), pcm.length);
    expect(wav.sublist(44), pcm);
  });

  test('拒绝空值、无声、过短或不完整的录音，仍可重新录制', () async {
    for (final pcm in [null, Uint8List(32000), clip(1000), clip(32001)]) {
      record = () async => pcm;
      await input.start();
      await expectLater(input.stop(), rejected);
    }
    record = () async => clip();
    await input.start();
    expect(await input.stop(), hasLength(32044));
  });

  test('录音最长 30 秒，拒绝超长数据', () async {
    record = () async => clip(960000);
    await input.start();
    expect(await input.stop(), hasLength(960044));
    record = () async => clip(960002);
    await input.start();
    await expectLater(input.stop(), rejected);
  });

  test('取消时释放麦克风，重复操作不触发多次录音', () async {
    await expectLater(input.stop(), rejected);
    await input.start();
    await expectLater(input.start(), rejected);
    await input.cancel();
    await expectLater(input.stop(), rejected);
    expect(calls, ['start', 'cancel']);
  });

  test('取消后的延迟音频不交付，也不会影响下一条录音', () async {
    final pending = Completer<Uint8List>();
    record = () => pending.future;
    await input.start();
    final stopped = expectLater(input.stop(), rejected);
    await input.cancel();
    await input.start();
    pending.complete(clip());
    await stopped;
    record = () async => clip();
    expect(await input.stop(), hasLength(32044));
    expect(calls, ['start', 'stop', 'cancel', 'start', 'stop']);
  });

  test('麦克风不可用时保留原生错误提示', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'microphone', message: '无法录音');
    });
    await expectLater(
      input.start(),
      throwsA(
        isA<SpeechException>().having((e) => e.message, 'message', '无法录音'),
      ),
    );
  });
}
