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
  late HttpServer server;
  late AiSettings settings;
  late Future<void> Function(HttpRequest request, String body) handle;
  var requests = 0;

  setUp(() async {
    requests = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    settings = AiSettings(
      baseUrl: 'http://127.0.0.1:${server.port}/relay/v1',
      model: 'deepseek-v4.1-flash',
      apiKey: 'test-placeholder',
    );
    server.listen((request) async {
      requests++;
      final body = await utf8.decoder.bind(request).join();
      await handle(request, body);
      await request.response.close();
    });
  });
  tearDown(() async {
    recognizer.cancel();
    await server.close(force: true);
  });

  void respond(HttpRequest request, Object reply, {String finish = 'stop'}) {
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({
        'choices': [
          {
            'finish_reason': finish,
            'message': {'content': jsonEncode(reply)},
          },
        ],
      }),
    );
  }

  Future<Recognition> recognize(
    List<String> inputs,
    Object reply, {
    String finish = 'stop',
    void Function(HttpRequest, Map)? check,
  }) {
    handle = (request, body) async {
      check?.call(request, jsonDecode(body) as Map);
      respond(request, reply, finish: finish);
    };
    return recognizer.recognize(settings, inputs, now);
  }

  test('通过兼容接口只发送本次输入，追问后补充时间并跨年', () async {
    const initial = '明天提醒我开会，记得带电脑';
    final ask = await recognize(
      [initial],
      {'action': 'ask', 'missing': 'time'},
    );
    expect(ask.question, isNotEmpty);
    expect(ask.reminder, isNull);
    const inputs = [initial, '下午三点'];
    final item = await recognize(
      inputs,
      meeting,
      check: (request, payload) {
        expect(request.method, 'POST');
        expect(request.uri.path, '/relay/v1/chat/completions');
        expect(
          request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer ${settings.apiKey}',
        );
        expect(payload['model'], settings.model);
        expect(payload['response_format'], {'type': 'json_object'});
        expect(jsonEncode(payload), isNot(contains(settings.apiKey)));
        final messages = payload['messages'] as List;
        expect(messages, hasLength(2));
        expect(messages.first['content'], contains(now.toIso8601String()));
        expect(jsonDecode(messages.last['content'] as String), inputs);
      },
    );
    expect(item.question, isNull);
    expect(item.title, '开会');
    expect(item.body, '带电脑');
    expect(item.reminder, DateTime(2027, 1, 1, 15));
    expect(item.repeat, RepeatRule.once);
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

  test('拒绝非新建操作、批量结果和被截断的输出', () async {
    final failure = throwsA(isA<RecognitionException>());
    for (final reply in [
      {'action': 'delete'},
      [meeting, milk],
      {'action': 'create_note', 'title': 1},
      {...milk, 'need_clarification': true},
      {...milk, 'title': '超长内容' * 30000},
    ]) {
      await expectLater(recognize(['买牛奶'], reply), failure);
    }
    await expectLater(recognize(['买牛奶'], milk, finish: 'length'), failure);
  });

  test('未启用或配置无效的请求不发出', () async {
    for (final invalid in [
      AiSettings(
        baseUrl: settings.baseUrl,
        model: settings.model,
        apiKey: settings.apiKey,
        enabled: false,
      ),
      AiSettings(baseUrl: settings.baseUrl, model: '', apiKey: settings.apiKey),
    ]) {
      await expectLater(
        recognizer.recognize(invalid, ['开会'], now),
        throwsA(isA<RecognitionException>()),
      );
    }
    expect(requests, 0);
  });

  test('不跟随中转重定向，错误信息不回显服务器响应或密钥', () async {
    for (final status in [303, 401, 429]) {
      handle = (request, _) async {
        request.response.statusCode = status;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          '${settings.baseUrl}/redirect',
        );
        request.response.write(settings.apiKey);
      };
      await expectLater(
        recognizer.recognize(settings, ['买牛奶'], now),
        throwsA(
          isA<RecognitionException>().having(
            (e) => e.message,
            'message',
            isNot(contains(settings.apiKey)),
          ),
        ),
      );
    }
    expect(requests, 3);
  });

  test('中转明确不支持 JSON 模式时仅重试一次，仍校验输出', () async {
    for (final valid in [true, false]) {
      handle = (request, body) async {
        final payload = jsonDecode(body) as Map;
        if (requests.isOdd) {
          expect(payload.containsKey('response_format'), isTrue);
          request.response.statusCode = 400;
          request.response.write(
            jsonEncode({
              'error': {
                'param': 'response_format',
                'code': 'unsupported_parameter',
              },
            }),
          );
        } else {
          expect(payload.containsKey('response_format'), isFalse);
          expect(payload['messages'].first['content'], contains('JSON'));
          respond(request, valid ? milk : {'action': 'delete'});
        }
      };
      final result = recognizer.recognize(settings, ['买牛奶'], now);
      if (valid) {
        expect((await result).title, '买牛奶');
      } else {
        await expectLater(result, throwsA(isA<RecognitionException>()));
      }
    }
    expect(requests, 4);
  });

  test('其他请求错误不自动重发，JSON 模式降级仅尝试一次', () async {
    for (final (status, reason, expected) in [
      (400, 'unsupported parameter: model', 1),
      (400, 'invalid response_format', 1),
      (403, 'response_format is not supported', 1),
      (400, 'response_format is not supported', 2),
    ]) {
      requests = 0;
      handle = (request, _) async {
        request.response.statusCode = status;
        request.response.write(reason);
      };
      await expectLater(
        recognizer.recognize(settings, ['买牛奶'], now),
        throwsA(isA<RecognitionException>()),
      );
      expect(requests, expected);
    }
  });

  test('可取消等待中的识别，下一次请求不受影响', () async {
    final connected = Completer<void>();
    final release = Completer<void>();
    handle = (request, _) async {
      connected.complete();
      await release.future;
    };
    final cancelled = expectLater(
      recognizer.recognize(settings, ['开会'], now),
      throwsA(isA<RecognitionException>()),
    );
    await connected.future;
    recognizer.cancel();
    release.complete();
    final note = await recognize(['买牛奶'], milk);
    await cancelled;
    expect(note.title, '买牛奶');
  });

  test('旧配置沿用文字服务，语音使用同一中转和原生模型路径', () {
    final old = jsonDecode(settings.encode()) as Map;
    old.remove('audioModel');
    final upgraded = AiSettings.decode(jsonEncode(old));
    expect(upgraded.model, settings.model);
    expect(upgraded.audioModel, 'DM Gemini-3.6-flash');
    expect(
      upgraded.audioUri.toString(),
      'http://127.0.0.1:${server.port}/relay/v1beta/models/DM%20Gemini-3.6-flash:streamGenerateContent?alt=sse',
    );
    final custom = AiSettings.decode(
      jsonEncode({...old, 'audioModel': '语音 Gemini'}),
    );
    expect(AiSettings.decode(custom.encode()).audioModel, '语音 Gemini');
    for (final invalid in ['../redirect', '', 'models/x', '?key=x', 1]) {
      expect(
        () => AiSettings.decode(jsonEncode({...old, 'audioModel': invalid})),
        throwsFormatException,
      );
    }
  });

  final wav = Uint8List.fromList([82, 73, 70, 70, ...List.filled(52, 0), 1, 2]);
  Map<String, dynamic> chunk(String content, {String? finish}) => {
    'candidates': [
      {
        'index': 0,
        'finishReason': ?finish,
        'content': {
          'parts': [
            {'text': '只供推理，不能写入', 'thought': true},
            {'text': content},
          ],
        },
      },
    ],
  };
  String eventLine(Object item) => 'data: ${jsonEncode(item)}\r\n\r\n';
  Future<Recognition> audio(
    String reply, {
    List<String> prior = const [],
    void Function(HttpRequest, Map)? check,
    AiSettings? config,
  }) {
    handle = (req, body) async {
      check?.call(req, jsonDecode(body) as Map);
      req.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      req.response.add(utf8.encode(reply));
    };
    return recognizer.recognizeAudio(config ?? settings, prior, wav, now);
  }

  test('Gemini 只上传一段 WAV，文字开关关闭也能识别，思考部分不入库', () async {
    final config = AiSettings(
      baseUrl: settings.baseUrl,
      apiKey: settings.apiKey,
      model: settings.model,
      enabled: false,
    );
    const source = '明天下午三点开会，带电脑';
    final reply = jsonEncode({...meeting, 'transcript': source});
    final stream = [
      ': keepalive\n\n',
      eventLine(chunk(reply.substring(0, 15))),
      eventLine(chunk(reply.substring(15), finish: 'STOP')),
      eventLine({'usageMetadata': {}}),
    ].join();
    final item = await audio(
      stream,
      config: config,
      check: (request, data) {
        expect(request.requestedUri, settings.audioUri);
        expect(request.headers.value('x-goog-api-key'), settings.apiKey);
        expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
        expect(jsonEncode(data), isNot(contains(settings.apiKey)));
        final parts = data['contents'].single['parts'] as List;
        expect(parts, hasLength(2));
        expect(parts.first['text'], contains(now.toIso8601String()));
        expect(parts.last['inlineData'], {
          'mimeType': 'audio/wav',
          'data': base64Encode(wav),
        });
        expect(
          data['generationConfig']['responseMimeType'],
          'application/json',
        );
      },
    );
    expect(item.transcript, source);
    expect(item.title, '开会');
    expect(item.reminder, DateTime(2027, 1, 1, 15));
    expect(requests, 1);
  });

  test('语音追问只携带前文转写，补充回答保留日期和事项', () async {
    const first = '明天提醒我给客户打电话';
    final ask = await audio(
      jsonEncode(
        chunk(
          jsonEncode({'action': 'ask', 'missing': 'time', 'transcript': first}),
          finish: 'STOP',
        ),
      ),
    );
    expect(ask.question, isNotEmpty);
    expect(ask.reminder, isNull);
    final reply = jsonEncode({
      ...meeting,
      'title': '给客户打电话',
      'body': '',
      'time': '14:30',
      'transcript': '下午两点半',
    });
    final item = await audio(
      eventLine(chunk(reply, finish: 'STOP')),
      prior: [ask.transcript],
      check: (req, data) {
        final parts = data['contents'].single['parts'] as List;
        expect(parts.first['text'], contains(jsonEncode([first])));
        expect(parts, hasLength(2));
      },
    );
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
      final result = await audio(
        eventLine(chunk(jsonEncode(data), finish: 'STOP')),
      );
      expect(result.question, isNotNull);
      expect(result.reminder, isNull);
    }
    final daily = await audio(
      eventLine(
        chunk(
          jsonEncode({
            ...meeting,
            'repeat': 'daily',
            'date': null,
            'time': '22:40',
            'transcript': '每天晚上十点四十分提醒我开会',
          }),
          finish: 'STOP',
        ),
      ),
    );
    expect(daily.repeat, RepeatRule.daily);
    expect(daily.reminder, DateTime(2026, 12, 31, 22, 40));
  });

  test('语音无声、截断、错误、多个候选或缺少原文时禁止写入', () async {
    final content = jsonEncode({...milk, 'transcript': '买牛奶'});
    final valid = eventLine(chunk(content, finish: 'STOP'));
    for (final raw in [
      eventLine(chunk('{"action":"no_audio"}', finish: 'STOP')),
      eventLine(chunk(jsonEncode(milk), finish: 'STOP')),
      eventLine(chunk(content)),
      eventLine(chunk(content, finish: 'MAX_TOKENS')),
      eventLine(chunk(content, finish: 'SAFETY')),
      eventLine({
        'candidates': [{}, {}],
      }),
      eventLine({
        'error': {'message': settings.apiKey},
      }),
      valid +
          eventLine({
            'error': {'message': '截断'},
          }),
      '$valid$valid',
      'data: [DONE]\n\n',
    ]) {
      await expectLater(
        audio(raw),
        throwsA(
          isA<RecognitionException>().having(
            (e) => e.message,
            'message',
            isNot(contains(settings.apiKey)),
          ),
        ),
      );
    }
  });

  test('语音不跟随重定向，不自动重传，中途取消不会返回结果', () async {
    handle = (req, _) async {
      req.response.statusCode = 307;
      req.response.headers.set(
        HttpHeaders.locationHeader,
        '${settings.baseUrl}/redirect',
      );
    };
    await expectLater(
      recognizer.recognizeAudio(settings, [], wav, now),
      throwsA(isA<RecognitionException>()),
    );
    expect(requests, 1);
    final started = Completer<void>();
    final finish = Completer<void>();
    handle = (req, _) async {
      started.complete();
      await finish.future;
    };
    final pending = expectLater(
      recognizer.recognizeAudio(settings, [], wav, now),
      throwsA(isA<RecognitionException>()),
    );
    await started.future;
    recognizer.cancel();
    finish.complete();
    await pending;
    expect(requests, 2);
  });

  String delta(Map<String, Object?> fields, {int index = 0, String? finish}) {
    final chunk = {
      'choices': [
        {'index': index, 'delta': fields, 'finish_reason': finish},
      ],
    };
    return 'data: ${jsonEncode(chunk)}\n\n';
  }

  const done = 'data: [DONE]\n\n';
  final stop = delta({}, finish: 'stop');

  Future<Recognition> streamed(
    List<String> inputs,
    String events, {
    bool split = false,
  }) {
    handle = (request, body) async {
      final messages = jsonDecode(body)['messages'] as List;
      expect(jsonDecode(messages.last['content'] as String), inputs);
      final response = request.response;
      response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      final bytes = utf8.encode(events);
      if (split) {
        // Split the SSE prefix, then split the UTF-8 bytes of 开.
        final cut =
            utf8.encode(events.substring(0, events.indexOf('开'))).length + 1;
        response.add(bytes.sublist(0, 2));
        await response.flush();
        response.add(bytes.sublist(2, cut));
        await response.flush();
        response.add(bytes.sublist(cut));
      } else {
        response.add(bytes);
      }
    };
    return recognizer.recognize(settings, inputs, now);
  }

  test('中转返回分块 SSE 时拼接中文正文，忽略思考内容和用量', () async {
    final json = jsonEncode(meeting);
    final cut = json.indexOf('开') + 1;
    final events = [
      delta({'role': 'assistant', 'content': ''}),
      ': keep-alive\n\n',
      delta({'reasoning_content': '这段不应写入正文', 'content': null}),
      delta({'content': json.substring(0, cut)}),
      delta({'content': json.substring(cut)}),
      stop,
      'data: {"choices":[],"usage":{"total_tokens":100}}\n\n',
      done,
    ].join().replaceAll('\n', '\r\n');
    final item = await streamed(['明天下午三点提醒我开会，记得带电脑。'], events, split: true);
    expect(item.title, '开会');
    expect(item.body, '带电脑');
    expect(item.reminder, DateTime(2027, 1, 1, 15));
    expect(item.question, isNull);
    expect(requests, 1);
  });

  test('SSE 允许仅以 DONE 或 stop 结束，追问补充后保留原事项和日期', () async {
    const first = '明天提醒我给客户打电话。';
    final question = delta({'content': '{"action":"ask","missing":"time"}'});
    final ask = await streamed([first], question + done);
    expect(ask.question, isNotEmpty);
    expect(ask.reminder, isNull);

    final reply = {...meeting, 'title': '给客户打电话', 'body': '', 'time': '14:30'};
    final item = await streamed([
      first,
      '下午两点半。',
    ], delta({'content': jsonEncode(reply)}) + stop);
    expect(item.question, isNull);
    expect(item.title, '给客户打电话');
    expect(item.reminder, DateTime(2027, 1, 1, 14, 30));
    expect(requests, 2);
  });

  test('SSE 缺结束标志、异常终止或正文不完整时拒绝保存', () async {
    final valid = delta({'content': jsonEncode(milk)});
    for (final stream in [
      valid,
      valid + delta({}, finish: 'length') + done,
      delta({'content': '{"action":'}) + stop + done,
      delta({'reasoning_content': jsonEncode(milk)}) + stop + done,
    ]) {
      await expectLater(
        streamed(['买牛奶'], stream),
        throwsA(isA<RecognitionException>()),
      );
    }
  });

  test('SSE 不混合多个候选，出现错误事件或无效数据时拒绝保存', () async {
    final valid = delta({'content': jsonEncode(milk)});
    for (final stream in [
      delta({'content': jsonEncode(milk)}, index: 1) + stop + done,
      valid + delta({'content': ''}, index: 1) + stop + done,
      '${valid}data: {"error":{"message":"服务异常"}}\n\n$stop$done',
      '${valid}data: invalid\n\n$stop$done',
    ]) {
      await expectLater(
        streamed(['买牛奶'], stream),
        throwsA(isA<RecognitionException>()),
      );
    }
  });
}
