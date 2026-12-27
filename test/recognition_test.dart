import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shike/ai_settings.dart';
import 'package:shike/notes.dart';
import 'package:shike/recognition.dart';

void main() {
  final now = DateTime(2026, 12, 31, 17, 45, 12);
  final recognizer = ReminderRecognizer();
  const meeting = {
    'action': 'create_reminder',
    'title': '开会',
    'body': '带电脑',
    'repeat': 'once',
    'date': 'tomorrow',
    'time': '15:00',
  };
  const milk = {'action': 'create_note', 'title': '买牛奶', 'body': ''};
  const fields = {
    'action',
    'title',
    'body',
    'repeat',
    'time',
    'date',
    'afterMinutes',
    'weekday',
    'missing',
    'transcript',
  };
  // One second of synthetic 16 kHz mono PCM16, without opening a microphone.
  final wav = Uint8List(44 + 32000)
    ..setAll(0, 'RIFF'.codeUnits)
    ..setAll(4, [36, 125, 0, 0])
    ..setAll(8, 'WAVEfmt '.codeUnits)
    ..setAll(16, [16, 0, 0, 0, 1, 0, 1, 0])
    ..setAll(24, [128, 62, 0, 0, 0, 125, 0, 0, 2, 0, 16, 0])
    ..setAll(36, 'data'.codeUnits)
    ..setAll(40, [0, 125, 0, 0])
    ..fillRange(44, 32044, 1);
  late HttpServer server;
  late AiSettings settings;
  late Future<void> Function(HttpResponse response) handle;
  late HttpRequest lastRequest;
  late Map<String, dynamic> payload;
  var requests = 0;
  final failure = throwsA(isA<RecognitionException>());

  setUp(() async {
    requests = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    settings = AiSettings.forTesting(
      port: server.port,
      apiKey: 'test-placeholder',
      enabled: true,
    );
    handle = (_) async => fail('不应发送识别请求');
    server.listen((request) async {
      requests++;
      lastRequest = request;
      try {
        final body = await utf8.decoder.bind(request).join();
        payload = jsonDecode(body) as Map<String, dynamic>;
        request.response.headers.contentType = ContentType.json;
        await handle(request.response);
      } finally {
        await request.response.close();
      }
    });
  });
  tearDown(() async {
    recognizer.cancel();
    await server.close(force: true);
  });

  // Strict schemas require nulls for all unused properties.
  Map<String, Object?> filled(Map<String, Object?> reply) => {
    for (final key in fields) key: null,
    ...reply,
  };

  Map<String, Object?> message(String text) => {
    'type': 'message',
    'role': 'assistant',
    'status': 'completed',
    'content': [
      {'type': 'output_text', 'text': text},
    ],
  };

  Map<String, Object?> responseWith(List<Object> output) => {
    'status': 'completed',
    'output': output,
  };

  void respond(Map<String, Object?> reply) {
    handle = (response) async {
      response.write(
        jsonEncode(responseWith([message(jsonEncode(filled(reply)))])),
      );
    };
  }

  Future<Recognition> recognize(
    List<String> inputs,
    Map<String, Object?> reply,
  ) {
    respond(reply);
    return recognizer.recognize(settings, inputs, now);
  }

  Future<Recognition> audio(
    Map<String, Object?> reply, {
    List<String> prior = const [],
    AiSettings? config,
  }) {
    respond(reply);
    return recognizer.recognizeAudio(config ?? settings, prior, wav, now);
  }

  void checkRequest(List<String> inputs, {bool voice = false}) {
    expect(lastRequest.method, 'POST');
    expect(
      lastRequest.requestedUri,
      Uri.parse('${settings.baseUrl}/responses'),
    );
    expect(lastRequest.headers.contentType?.mimeType, 'application/json');
    expect(
      lastRequest.headers.value(HttpHeaders.authorizationHeader),
      'Bearer ${settings.apiKey}',
    );
    expect(lastRequest.headers.value('x-goog-api-key'), isNull);
    expect(jsonEncode(payload), isNot(contains(settings.apiKey)));
    expect(payload['model'], 'gpt-6.3-astra');
    expect(payload['store'], isFalse);
    expect(payload['stream'], isFalse);
    expect(payload['instructions'], contains(now.toIso8601String()));
    expect(payload['input'], [
      {
        'role': 'user',
        'content': [
          {'type': 'input_text', 'text': jsonEncode(inputs)},
          if (voice)
            {
              'type': 'input_audio',
              'audio_url': 'data:audio/wav;base64,${base64Encode(wav)}',
            },
        ],
      },
    ]);
    final format = payload['text']['format'] as Map;
    expect(format['type'], 'json_schema');
    expect(format['name'], isNotEmpty);
    expect(format['strict'], isTrue);
    final schema = format['schema'] as Map;
    expect(schema['type'], 'object');
    expect(schema['additionalProperties'], isFalse);
    expect(schema['required'], unorderedEquals(fields));
    expect((schema['properties'] as Map).keys, unorderedEquals(fields));
  }

  test('默认地址固定为官方接口，切换文字识别不影响模型和测试地址', () {
    const direct = AiSettings.forTesting(apiKey: 'test-placeholder');
    expect(direct.baseUrl, 'https://api.openai.com/v1');
    expect(direct.model, 'gpt-6.3-astra');
    expect(direct.enabled, isFalse);
    final disabled = settings.withEnabled(false);
    expect(disabled.enabled, isFalse);
    expect(disabled.model, direct.model);
    expect(disabled.baseUrl, 'http://127.0.0.1:${server.port}/v1');
    expect(disabled.apiKey, settings.apiKey);
    expect(requests, 0);
  });

  test('文字使用 Responses 严格结构，只发送当前对话，追问后补充时间并跨年', () async {
    const initial = '明天提醒我开会，记得带电脑';
    final ask = await recognize(
      [initial],
      {'action': 'ask', 'missing': 'time'},
    );
    expect(ask.question, isNotEmpty);
    expect(ask.reminder, isNull);
    const inputs = [initial, '下午三点'];
    final item = await recognize(inputs, meeting);
    checkRequest(inputs);
    expect(item.question, isNull);
    expect(item.title, '开会');
    expect(item.body, '带电脑');
    expect(item.transcript, isEmpty);
    expect(item.reminder, DateTime(2027, 1, 1, 15));
    expect(item.repeat, RepeatRule.once);
    expect(requests, 2);
  });

  test('相对时间保留秒，普通待办不设置提醒', () async {
    final relative = await recognize(
      ['半小时后提醒我收衣服'],
      {
        'action': 'create_reminder',
        'title': '收衣服',
        'body': '',
        'repeat': 'once',
        'afterMinutes': 30,
      },
    );
    expect(relative.reminder, DateTime(2026, 12, 31, 18, 15, 12));
    final note = await recognize(['帮我记一下买牛奶'], milk);
    expect(note.title, '买牛奶');
    expect(note.reminder, isNull);
    expect(note.question, isNull);
    final changed = await recognize(['明天提醒我买牛奶', '不用提醒，只记待办'], milk);
    expect(changed.title, '买牛奶');
    expect(changed.reminder, isNull);
  });

  test('上午下午不明确时继续追问，补充后可保存', () async {
    const text = '明天三点开会';
    final first = await recognize([text], meeting);
    expect(first.question, contains('上午'));
    expect(first.reminder, isNull);
    final item = await recognize([text, '下午'], meeting);
    expect(item.reminder, DateTime(2027, 1, 1, 15));
    final date = await recognize(
      ['2028年2月29日15:00开会'],
      {...meeting, 'date': '2028-02-29'},
    );
    expect(date.reminder, DateTime(2028, 2, 29, 15));
  });

  test('每天和每周都从下一个有效时刻开始', () async {
    final daily = await recognize(
      ['每天下午三点开会'],
      {...meeting, 'repeat': 'daily', 'date': null},
    );
    expect(daily.repeat, RepeatRule.daily);
    expect(daily.reminder, DateTime(2027, 1, 1, 15));
    for (final (day, date) in [(4, 7), (5, 1)]) {
      final weekly = await recognize(
        ['每周${day == 4 ? '四' : '五'} 15:00 开会'],
        {...meeting, 'repeat': 'weekly', 'date': null, 'weekday': day},
      );
      expect(weekly.repeat, RepeatRule.weekly);
      expect(weekly.reminder, DateTime(2027, 1, date, 15));
    }
  });

  test('兼容语音转写的繁体字和全角时刻', () async {
    final weekly = await recognize(
      ['每週五下午兩點開會'],
      {
        ...meeting,
        'repeat': 'weekly',
        'date': null,
        'weekday': 5,
        'time': '14:00',
      },
    );
    expect(weekly.reminder, DateTime(2027, 1, 1, 14));
    final relative = await recognize(
      ['半個小時後開會'],
      {...meeting, 'date': null, 'time': null, 'afterMinutes': 30},
    );
    expect(relative.reminder, now.add(const Duration(minutes: 30)));
    final absolute = await recognize(['明天１５：００開會'], meeting);
    expect(absolute.reminder, DateTime(2027, 1, 1, 15));
  });

  test('每周缺星期时不接受模型猜测，支持补充星期并拒绝静默降级周期', () async {
    final weekly = {...meeting, 'repeat': 'weekly', 'date': null, 'weekday': 5};
    final ask = await recognize(['每周下午三点开会'], weekly);
    expect(ask.question, contains('星期几'));
    final corrected = await recognize(['每周下午三点开会', '星期五'], weekly);
    expect(corrected.reminder, DateTime(2027, 1, 1, 15));
    for (final (input, reply) in [
      ('每周一下午三点开会', weekly),
      ('每个工作日下午三点开会', {...meeting, 'repeat': 'daily', 'date': null}),
      ('每月一号下午三点开会', meeting),
      ('每天下午三点开会', meeting),
    ]) {
      expect((await recognize([input], reply)).question, isNotNull);
    }
  });

  test('无明确时间时拦截默认时刻和降级待办，错误日期、时刻和周期需追问', () async {
    for (final (text, reply) in [
      ('明天提醒我开会', meeting),
      ('提醒我买牛奶', milk),
      ('明天15:00开会', {...meeting, 'title': ''}),
      ('今天下午三点开会', {...meeting, 'date': 'today'}),
      ('2月30日下午三点开会', {...meeting, 'date': '2027-02-30'}),
      ('明天25:00开会', {...meeting, 'time': '25:00'}),
      ('每月1日15:00开会', {...meeting, 'repeat': 'monthly'}),
      ('每周15:00开会', {...meeting, 'repeat': 'weekly', 'date': null}),
      ('明天下午三点开会', {...meeting, 'repeat': 'daily', 'date': null}),
    ]) {
      final result = await recognize([text], reply);
      expect(result.question, isNotEmpty, reason: text);
      expect(result.reminder, isNull);
    }
  });

  test('文字识别关闭时，麦克风仍能用同一模型提交一段 WAV', () async {
    const source = '明天下午三点开会，带电脑';
    final item = await audio({
      ...meeting,
      'transcript': source,
    }, config: settings.withEnabled(false));
    checkRequest([], voice: true);
    expect(item.transcript, source);
    expect(item.title, '开会');
    expect(item.reminder, DateTime(2027, 1, 1, 15));
    expect(requests, 1);
  });

  test('语音追问只携带前文转写，补充回答保留日期和事项', () async {
    const first = '明天提醒我给客户打电话';
    final ask = await audio({
      'action': 'ask',
      'missing': 'time',
      'transcript': first,
    });
    expect(ask.question, isNotEmpty);
    expect(ask.reminder, isNull);
    final item = await audio(
      {
        ...meeting,
        'title': '给客户打电话',
        'body': '',
        'time': '14:30',
        'transcript': '下午两点半',
      },
      prior: [ask.transcript],
    );
    checkRequest([first], voice: true);
    expect(item.transcript, '下午两点半');
    expect(item.title, '给客户打电话');
    expect(item.reminder, DateTime(2027, 1, 1, 14, 30));
    expect(requests, 2);
  });

  test('语音结果仍须通过本地提醒时间和周期校验', () async {
    for (final data in [
      {...meeting, 'transcript': '明天提醒我开会'},
      {...milk, 'transcript': '明天提醒我买牛奶'},
      {...meeting, 'transcript': '每天下午三点提醒我开会'},
    ]) {
      final result = await audio(data);
      expect(result.question, isNotNull);
      expect(result.reminder, isNull);
      expect(result.transcript, data['transcript']);
    }
    final daily = await audio({
      ...meeting,
      'repeat': 'daily',
      'date': null,
      'time': '22:40',
      'transcript': '每天晚上十点四十分提醒我开会',
    });
    expect(daily.repeat, RepeatRule.daily);
    expect(daily.reminder, DateTime(2026, 12, 31, 22, 40));
  });

  test('拒绝无声录音、缺少有效转写或文字响应伪造的语音原文', () async {
    await expectLater(
      audio({'action': 'no_audio'}, prior: ['明天下午三点开会']),
      throwsA(
        isA<RecognitionException>().having(
          (e) => e.message,
          'message',
          contains('没有听清'),
        ),
      ),
    );
    for (final transcript in [null, '  ', 123]) {
      await expectLater(audio({...milk, 'transcript': transcript}), failure);
    }
    await expectLater(
      recognize(['买牛奶'], {...milk, 'transcript': '买牛奶'}),
      failure,
    );
  });

  test('禁用文字、无效密钥、空输入和越界音频均不发请求', () async {
    await expectLater(
      recognizer.recognize(settings.withEnabled(false), ['开会'], now),
      failure,
    );
    for (final key in ['', 'invalid key', 'invalid\nkey']) {
      final invalid = AiSettings.forTesting(
        apiKey: key,
        enabled: true,
        port: server.port,
      );
      await expectLater(recognizer.recognize(invalid, ['开会'], now), failure);
      await expectLater(
        recognizer.recognizeAudio(invalid, [], wav, now),
        failure,
      );
    }
    for (final length in [0, 44, 44 + 30 * 32000 + 1]) {
      await expectLater(
        recognizer.recognizeAudio(settings, [], Uint8List(length), now),
        failure,
      );
    }
    expect(
      (await recognizer.recognize(settings, ['  '], now)).question,
      isNotEmpty,
    );
    expect(requests, 0);
  });

  test('非流式响应允许跨字节分块，忽略推理内容', () async {
    handle = (response) async {
      final raw = jsonEncode(
        responseWith([
          {
            'type': 'reasoning',
            'summary': [
              {'type': 'summary_text', 'text': jsonEncode(filled(milk))},
            ],
          },
          message(jsonEncode(filled(meeting))),
        ]),
      );
      final bytes = utf8.encode(raw);
      final cut = utf8.encode(raw.substring(0, raw.indexOf('开'))).length + 1;
      response.add(bytes.sublist(0, cut));
      await response.flush();
      response.add(bytes.sublist(cut));
    };
    final item = await recognizer.recognize(settings, ['明天15:00开会，带电脑'], now);
    expect(item.title, '开会');
    expect(item.body, '带电脑');
    expect(item.reminder, DateTime(2027, 1, 1, 15));
    expect(requests, 1);
  });

  test('拒绝非新建操作、字段不完整、类型异常、批量或过大的结果', () async {
    for (final reply in <Object>[
      filled({'action': 'delete'}),
      filled({'action': 'unsupported'}),
      filled({'action': 'ask', 'missing': 'unknown'}),
      [filled(meeting), filled(milk)],
      milk,
      filled({...milk, 'title': 1}),
      filled({...milk, 'missing': 'time'}),
      filled({...milk, 'need_clarification': true}),
      filled({...milk, 'title': '超长内容' * 30000}),
    ]) {
      handle = (response) async {
        response.write(jsonEncode(responseWith([message(jsonEncode(reply))])));
      };
      await expectLater(recognizer.recognize(settings, ['买牛奶'], now), failure);
    }
  });

  test('拒绝未完成、拒答、工具调用、多个回答和不完整的 JSON', () async {
    final valid = message(jsonEncode(filled(milk)));
    final completed = responseWith([valid]);
    final replies = [
      {...completed, 'status': 'incomplete'},
      {...completed, 'status': 'failed'},
      {
        ...completed,
        'incomplete_details': {'reason': 'max_output_tokens'},
      },
      {
        ...completed,
        'error': {'message': settings.apiKey},
      },
      responseWith([]),
      responseWith([
        {'type': 'reasoning'},
      ]),
      responseWith([
        {'type': 'function_call'},
        valid,
      ]),
      responseWith([valid, valid]),
      responseWith([
        {...valid, 'role': 'user'},
      ]),
      responseWith([
        {...valid, 'status': 'incomplete'},
      ]),
      responseWith([
        {
          ...valid,
          'content': [
            {'type': 'refusal', 'refusal': '拒绝'},
          ],
        },
      ]),
      responseWith([
        {
          ...valid,
          'content': [...valid['content'] as List, ...valid['content'] as List],
        },
      ]),
      responseWith([message('{"action":')]),
    ];
    for (final reply in replies) {
      handle = (response) async => response.write(jsonEncode(reply));
      await expectLater(recognizer.recognize(settings, ['买牛奶'], now), failure);
    }
    expect(requests, replies.length);
  });

  test('不再解析旧聊天、语音及事件流格式，也不降级重试', () async {
    final text = jsonEncode(filled(milk));
    final cases = [
      jsonEncode({
        'choices': [
          {
            'message': {'content': text},
            'finish_reason': 'stop',
          },
        ],
      }),
      jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': text},
              ],
            },
            'finishReason': 'STOP',
          },
        ],
      }),
      'data: ${jsonEncode(responseWith([message(text)]))}\n\ndata: [DONE]\n\n',
    ];
    for (final raw in cases) {
      handle = (response) async {
        if (raw.startsWith('data:')) {
          response.headers.contentType = ContentType('text', 'event-stream');
        }
        response.add(utf8.encode(raw));
      };
      await expectLater(recognizer.recognize(settings, ['买牛奶'], now), failure);
      await expectLater(
        recognizer.recognizeAudio(settings, [], wav, now),
        failure,
      );
    }
    expect(requests, cases.length * 2);
  });

  for (final voice in [false, true]) {
    final label = voice ? '语音' : '文字';
    Future<Recognition> send() => voice
        ? recognizer.recognizeAudio(settings, [], wav, now)
        : recognizer.recognize(settings, ['买牛奶'], now);

    test('$label 不跟随重定向，不重发失败请求，错误信息不泄露密钥和响应', () async {
      for (final status in [303, 307, 400, 401, 403, 429, 500]) {
        handle = (response) async {
          response.statusCode = status;
          response.headers.set(
            HttpHeaders.locationHeader,
            '${settings.baseUrl}/redirect',
          );
          response.write('response_format is not supported ${settings.apiKey}');
        };
        final count = requests;
        await expectLater(
          send(),
          throwsA(
            isA<RecognitionException>().having(
              (e) => e.message,
              'message',
              allOf(
                isNot(contains(settings.apiKey)),
                isNot(contains('response_format')),
              ),
            ),
          ),
        );
        expect(requests, count + 1, reason: 'HTTP $status');
      }
    });

    test('$label 取消后不返回迟到结果，下一次识别不受影响', () async {
      final connected = Completer<void>();
      final release = Completer<void>();
      handle = (_) async {
        connected.complete();
        await release.future;
      };
      final cancelled = expectLater(send(), failure);
      await connected.future;
      recognizer.cancel();
      release.complete();
      final note = await recognize(['买牛奶'], milk);
      await cancelled;
      expect(note.title, '买牛奶');
      expect(requests, 2);
    });
  }
}
