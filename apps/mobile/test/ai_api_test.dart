import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_upload.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

class _Tokens implements TokenStore {
  @override
  String? token;

  @override
  Future<void> save(String t) async => token = t;

  @override
  Future<void> clear() async => token = null;
}

/// 요청을 기록하고 정해 둔 응답을 주는 작은 서버.
class _Server {
  late HttpServer http;
  final List<({String method, String path, Map<String, String> headers, List<int> body})> seen = [];
  int status = 200;
  Object reply = {};

  Future<void> start() async {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((req) async {
      final body = await req.fold<List<int>>([], (a, b) => a..addAll(b));
      final headers = <String, String>{};
      req.headers.forEach((k, v) => headers[k] = v.join(','));
      seen.add((method: req.method, path: req.uri.path, headers: headers, body: body));
      req.response.statusCode = status;
      if (reply is List<int>) {
        req.response.add(reply as List<int>);
      } else {
        req.response.write(jsonEncode(reply));
      }
      await req.response.close();
    });
  }

  Uri get base => Uri.parse('http://127.0.0.1:${http.port}');
}

Map<String, Object?> _job({String status = 'queued'}) => {
  'id': 'j1',
  'template': 'film_couple',
  'status': status,
  'variants': 2,
  'credits': 4,
  'results': 0,
  'error': null,
  'expired': false,
};

void main() {
  late _Server server;
  late _Tokens tokens;
  late HttpAiApi api;

  setUp(() async {
    // flutter_test 는 모든 HTTP 요청에 400 을 주는 가짜를 깐다. 이 파일은 진짜 로컬 서버와 말한다.
    HttpOverrides.global = null;
    server = _Server();
    await server.start();
    tokens = _Tokens();
    api = HttpAiApi(server.base, tokens);
  });
  tearDown(() => server.http.close(force: true));

  test('기기 토큰이 없을 때만 한 번 만들고 저장한다', () async {
    server
      ..status = 201
      ..reply = {'token': 'tok-1', 'user_id': 'u', 'credits': 0};
    await api.ensureDevice(birthYear: 1998);
    await api.ensureDevice(birthYear: 1998);
    expect(tokens.token, 'tok-1');
    expect(server.seen, hasLength(1));
    expect(jsonDecode(utf8.decode(server.seen.single.body)), {'birth_year': 1998});
  });

  test('여러 화면이 한꺼번에 불러도 기기는 한 번만 등록한다', () async {
    server
      ..status = 201
      ..reply = {'token': 'tok-1'};
    await Future.wait([api.ensureDevice(), api.ensureDevice(), api.ensureDevice()]);
    expect(server.seen, hasLength(1));
    // 실패했으면 다음엔 다시 등록할 수 있어야 한다.
    tokens.token = null;
    server.status = 500;
    await expectLater(api.ensureDevice(), throwsA(isA<AiApiException>()));
    server.status = 201;
    await api.ensureDevice();
    expect(tokens.token, 'tok-1');
  });

  test('옛 출입증으로 보낸 요청의 401 은 그 사이 새로 받은 출입증을 지우지 않는다', () async {
    tokens.token = 'old';
    final gate = Completer<void>();
    final slow = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => slow.close(force: true));
    slow.listen((req) async {
      await gate.future;
      req.response.statusCode = 401;
      req.response.write('{"error":{"code":"unauthorized"}}');
      await req.response.close();
    });
    final a = HttpAiApi(Uri.parse('http://127.0.0.1:${slow.port}'), tokens);
    final asked = expectLater(a.me(), throwsA(isA<AiApiException>()));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    tokens.token = 'new';
    gate.complete();
    await asked;
    expect(tokens.token, 'new');
    await expectLater(a.me(), throwsA(isA<AiApiException>()));
    expect(tokens.token, isNull, reason: '지금 출입증이 거절당했으면 지운다');
  });

  group('통신이 멈추면', () {
    late ServerSocket raw;
    final got = <Socket>[];
    late HttpAiApi short;
    var closed = false;

    /// 날것 소켓 서버: 머리만 주거나([head]) 아무 답도 안 한다.
    Future<void> serve(String head) async {
      raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      closed = false;
      raw.listen((s) {
        got.add(s);
        if (head.isNotEmpty) s.write(head);
        s.listen((_) {}, onDone: () => closed = true, onError: (Object _) => closed = true);
      });
      addTearDown(() {
        for (final s in got) {
          s.destroy();
        }
        got.clear();
        return raw.close();
      });
      tokens.token = 't';
      short = HttpAiApi(
        Uri.parse('http://127.0.0.1:${raw.port}'),
        tokens,
        timeout: const Duration(milliseconds: 300),
      );
    }

    final network = throwsA(isA<AiApiException>().having((e) => e.code, 'code', 'network'));

    test('답을 받다가 멈춰도 끝없이 기다리지 않고 네트워크 오류가 된다', () async {
      await serve('HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\n{');
      await expectLater(short.me().timeout(const Duration(seconds: 5)), network);
    });

    test('답이 없으면 보내기도 그만둔다 (뒤에서 계속 보내 모르는 작업이 생기지 않게)', () async {
      await serve('');
      await expectLater(short.me(), network);
      for (var i = 0; i < 40 && !closed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(closed, isTrue);
    });
  });

  test('말로 만들기: 적은 말과 지금 조각만 보내고, 답을 섞은 효과로 읽는다', () async {
    tokens.token = 'tok-1';
    server
      ..status = 200
      ..reply = {
        'pieces': {
          'glasses': {'from': 'heart_sun', 'color': '#FF8FC4'},
          'glitter': {'from': 'silver_dew', 'amount': 82},
        },
        'left_out': true,
      };
    Future<EffectWords> ask() => api.effectFromWords(
      '테만 분홍',
      now: const EffectMix({MixSlot.glasses: MixPiece('heart_sun', size: 70)}),
      pro: true,
      wearsGlasses: false,
    );
    final r = await ask();
    expect(r.leftOut, isTrue);
    expect(
      r.mix,
      const EffectMix({
        MixSlot.glasses: MixPiece('heart_sun', color: '#FF8FC4'),
        MixSlot.glitter: MixPiece('silver_dew', amount: 82),
      }),
    );
    expect(jsonDecode(utf8.decode(server.seen.single.body)), {
      'words': '테만 분홍',
      'now': {
        'glasses': {'from': 'heart_sun', 'size': 70},
      },
      'pro': true,
      'wears_glasses': false,
    });
    // 이 앱이 모르는 자리가 오면 반쪽으로 그리지 않고 못 만든 것으로 본다.
    server.reply = {
      'pieces': {
        'wings': {'from': 'geek'},
      },
      'left_out': false,
    };
    final odd = await ask();
    expect((odd.mix.isEmpty, odd.leftOut), (true, true));
  });

  test('만들기 요청은 토큰·글자 칸·사진을 순서대로 보낸다', () async {
    tokens.token = 'tok-1';
    server
      ..status = 202
      ..reply = _job();
    final job = await api.create(
      AiJobRequest(
        template: 'film_couple',
        images: [
          Uint8List.fromList([1, 2, 3]),
          Uint8List.fromList([7, 8, 9]),
        ],
        variants: 2,
        prompt: '  웃으면서  ',
        consentOther: true,
        clientKey: 'k-1',
      ),
    );
    expect(job.status, 'queued');
    final req = server.seen.single;
    expect(req.headers['authorization'], 'Bearer tok-1');
    expect(req.headers['content-type'], startsWith('multipart/form-data; boundary='));
    final text = latin1.decode(req.body);
    for (final s in [
      'name="template"\r\n\r\nfilm_couple',
      'name="variants"\r\n\r\n2',
      'name="client_key"\r\n\r\nk-1',
      'name="consent_other"\r\n\r\ntrue',
    ]) {
      expect(text, contains(s));
    }
    expect(utf8.decode(req.body, allowMalformed: true), contains('name="prompt"\r\n\r\n웃으면서\r\n'));
    final first = text.indexOf('\x01\x02\x03');
    final second = text.indexOf('\x07\x08\x09');
    expect(first, greaterThan(0));
    expect(second, greaterThan(first), reason: '사진 칸 순서를 지킨다');
  });

  test('소담 대화는 앞 작업 id 를 쉼표로 context 칸에 보내고, 없으면 칸이 없다', () async {
    tokens.token = 'tok-1';
    server
      ..status = 202
      ..reply = _job();
    await api.create(
      const AiJobRequest(
        template: 'free_edit',
        images: [],
        prompt: '더 밝게',
        clientKey: 'k-c',
        context: ['j-1', 'j-2'],
      ),
    );
    await api.create(
      const AiJobRequest(template: 'free_edit', images: [], prompt: '안녕', clientKey: 'k-d'),
    );
    expect(latin1.decode(server.seen[0].body), contains('name="context"\r\n\r\nj-1,j-2\r\n'));
    expect(latin1.decode(server.seen[1].body), isNot(contains('name="context"')));
  });

  test('지우기는 사진 뒤에 mask 칸(PNG)을 붙이고, 없으면 mask 칸이 없다', () async {
    tokens.token = 'tok-1';
    server
      ..status = 202
      ..reply = _job();
    await api.create(
      AiJobRequest(
        template: 'erase',
        images: [
          Uint8List.fromList([1, 2, 3]),
        ],
        mask: Uint8List.fromList([5, 6, 7]),
        clientKey: 'k-2',
      ),
    );
    await api.create(
      AiJobRequest(
        template: 'studio_profile',
        images: [
          Uint8List.fromList([1]),
        ],
        clientKey: 'k-3',
      ),
    );
    final withMask = latin1.decode(server.seen[0].body);
    expect(
      withMask,
      contains('name="mask"; filename="mask.png"\r\nContent-Type: image/png\r\n\r\n\x05\x06\x07'),
    );
    expect(withMask.indexOf('\x05\x06\x07'), greaterThan(withMask.indexOf('\x01\x02\x03')));
    expect(latin1.decode(server.seen[1].body), isNot(contains('name="mask"')));
  });

  test('신고는 서버 약속(openapi reportAiResult) 모양으로 보낸다 — 메모가 없으면 빼고', () async {
    tokens.token = 'tok-1';
    server
      ..status = 201
      ..reply = {'id': 'r1'};
    await api.report('j1', 1, reason: 'hateful', note: '싫어요');
    await api.report('j1', 0, reason: 'other');
    final a = server.seen[0];
    expect((a.method, a.path), ('POST', '/v1/ai/jobs/j1/results/1/report'));
    expect(a.headers['authorization'], 'Bearer tok-1');
    expect(a.headers['content-type'], startsWith('application/json'));
    expect(jsonDecode(utf8.decode(a.body)), {'reason': 'hateful', 'note': '싫어요'});
    expect(jsonDecode(utf8.decode(server.seen[1].body)), {'reason': 'other'});
  });

  test('앱의 신고 이유는 서버가 받는 이유와 같다', () {
    final yaml = File('../../server/openapi.yaml').readAsStringSync();
    final m = RegExp(r'reason: \{ type: string, enum: \[([a-z, ]+)\] \}').firstMatch(yaml)!;
    expect(m.group(1)!.split(', '), aiReportReasons);
  });

  test('내 사용자 id 는 /v1/me 의 user_id (결제 사용자 묶기, ADR 0025), 비었으면 오류', () async {
    tokens.token = 't';
    server.reply = {'user_id': '019b0000-0000-7000-8000-000000000001', 'credits': 3};
    expect(await api.userId(), '019b0000-0000-7000-8000-000000000001');
    server.reply = {'user_id': '', 'credits': 3};
    await expectLater(api.userId(), throwsA(isA<AiApiException>()));
  });

  test('로그인은 서버 약속(openapi loginGoogle·loginApple) 모양으로 보내고 계정 상태를 읽는다 (ADR 0026)', () async {
    tokens.token = 't';
    server.reply = {
      'user_id': 'acct',
      'credits': 5,
      'account': {'provider': 'google'},
    };
    final me = await api.loginGoogle('id-tok');
    expect((me.userId, me.credits, me.provider), ('acct', 5, 'google'));
    expect(server.seen.last.path, '/v1/auth/google');
    expect(jsonDecode(utf8.decode(server.seen.last.body)), {'id_token': 'id-tok'});
    await api.loginApple('code-1');
    expect(server.seen.last.path, '/v1/auth/apple');
    expect(jsonDecode(utf8.decode(server.seen.last.body)), {'authorization_code': 'code-1'});
    server.reply = {'user_id': 'u', 'credits': 0, 'account': null};
    expect((await api.me()).provider, isNull);
  });

  test('로그아웃은 서버가 못 받아도 기기 토큰을 지운다', () async {
    tokens.token = 't';
    final port = server.http.port;
    await server.http.close(force: true);
    final dead = HttpAiApi(Uri.parse('http://127.0.0.1:$port'), tokens);
    await dead.logout();
    expect(tokens.token, isNull);
  });

  test('계정 삭제는 서버가 지웠을 때만 토큰을 지우고, 실패하면 그대로 (다시 시도할 수 있게)', () async {
    tokens.token = 't';
    server
      ..status = 503
      ..reply = {
        'error': {'code': 'db_unavailable', 'message': 'db_unavailable'},
      };
    await expectLater(api.deleteAccount(), throwsA(isA<AiApiException>()));
    expect(tokens.token, 't');
    server
      ..status = 204
      ..reply = <int>[];
    await api.deleteAccount();
    expect(server.seen.last.method, 'DELETE');
    expect(server.seen.last.path, '/v1/me');
    expect(tokens.token, isNull);
  });

  test('서버 오류 코드를 그대로 돌려준다', () async {
    tokens.token = 't';
    server
      ..status = 402
      ..reply = {
        'error': {'code': 'insufficient_credits', 'message': 'insufficient_credits'},
      };
    await expectLater(
      api.credits(),
      throwsA(isA<AiApiException>().having((e) => e.code, 'code', 'insufficient_credits')),
    );
  });

  test('토큰이 사라졌으면 지우고 다음에 새로 만든다', () async {
    tokens.token = 'old';
    server
      ..status = 401
      ..reply = {
        'error': {'code': 'unauthorized', 'message': 'unauthorized'},
      };
    await expectLater(api.credits(), throwsA(isA<AiApiException>()));
    expect(tokens.token, isNull);
  });

  test('비밀번호가 틀린 401(bad_login)은 기기 토큰을 지우지 않는다 (익명 크레딧을 잃지 않게)', () async {
    tokens.token = 'device';
    server
      ..status = 401
      ..reply = {
        'error': {'code': 'bad_login', 'message': 'bad_login'},
      };
    await expectLater(
      api.passwordLogin(email: 'a@b.com', password: 'wrong-pass-1'),
      throwsA(isA<AiApiException>().having((e) => e.code, 'code', 'bad_login')),
    );
    expect(tokens.token, 'device');
  });

  test('카카오·이메일 가입·로그인·비밀번호 찾기는 서버 약속(openapi) 모양으로 보낸다 (ADR 0027)', () async {
    tokens.token = 't';
    server.reply = {
      'user_id': 'acct',
      'credits': 2,
      'account': {'provider': 'password'},
    };
    await api.loginKakao('kakao-id');
    expect(server.seen.last.path, '/v1/auth/kakao');
    expect(jsonDecode(utf8.decode(server.seen.last.body)), {'id_token': 'kakao-id'});
    final me = await api.passwordSignup(
      email: 'a@b.com',
      password: 'blue-sky-2026',
      birthYear: 2001,
    );
    expect(me.provider, 'password');
    expect(server.seen.last.path, '/v1/auth/password/signup');
    expect(jsonDecode(utf8.decode(server.seen.last.body)), {
      'email': 'a@b.com',
      'password': 'blue-sky-2026',
      'birth_year': 2001,
    });
    await api.passwordSignup(email: 'a@b.com', password: 'blue-sky-2026');
    expect(jsonDecode(utf8.decode(server.seen.last.body)), isNot(contains('birth_year')));
    await api.passwordLogin(email: 'a@b.com', password: 'blue-sky-2026');
    expect(server.seen.last.path, '/v1/auth/password/login');
    await api.passwordResetFinish(email: 'a@b.com', code: '012345', newPassword: 'new-sky-2027');
    expect(server.seen.last.path, '/v1/auth/password/reset/finish');
    expect(jsonDecode(utf8.decode(server.seen.last.body)), {
      'email': 'a@b.com',
      'code': '012345',
      'new_password': 'new-sky-2027',
    });
    server
      ..status = 204
      ..reply = <int>[];
    await api.passwordResetStart('a@b.com');
    expect(server.seen.last.path, '/v1/auth/password/reset/start');
    server
      ..status = 200
      ..reply = {'password_reset': true};
    tokens.token = null;
    expect((await api.authOptions()).passwordReset, isTrue, reason: '기기 토큰 없이도 읽는다');
    expect(server.seen.last.headers.containsKey('authorization'), isFalse);
  });

  test('서버에 닿지 못하면 network 오류', () async {
    tokens.token = 't';
    final port = server.http.port;
    await server.http.close(force: true);
    final dead = HttpAiApi(Uri.parse('http://127.0.0.1:$port'), tokens);
    await expectLater(
      dead.credits(),
      throwsA(isA<AiApiException>().having((e) => e.code, 'code', 'network')),
    );
  });

  test('결과 사진은 바이트 그대로 받는다', () async {
    tokens.token = 't';
    server.reply = <int>[137, 80, 78, 71];
    expect(await api.result('j1', 0), [137, 80, 78, 71]);
    expect(server.seen.single.path, '/v1/ai/jobs/j1/results/0');
  });

  test('같은 화면이 만든 열쇠는 서로 다르다', () {
    final keys = {for (var i = 0; i < 50; i++) newClientKey()};
    expect(keys, hasLength(50));
    expect(keys.first, hasLength(32));
  });

  testWidgets('올리기 전에 긴 변을 줄이고 PNG 로 다시 그린다', (tester) async {
    await tester.runAsync(() async {
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawRect(
        const ui.Rect.fromLTWH(0, 0, 3000, 1000),
        ui.Paint()..color = const ui.Color(0xFFD63A62),
      );
      final img = await rec.endRecording().toImage(3000, 1000);
      final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      final out = await prepareForUpload(png);
      expect(out.sublist(0, 4), [137, 80, 78, 71]);
      final codec = await ui.instantiateImageCodec(out);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 2048);
      expect(frame.image.height, 683);
    });
  });
}
