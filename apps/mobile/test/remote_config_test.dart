// 원격 설정 (설계서 11.3): 켤 때 저장해 둔 값을 읽고, 서버에서 새로 받은 값은 다음 실행부터.
import 'dart:convert';

import 'package:beautychange/core/config/remote_config_store.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

String _stored(Map<String, Object?> v) => jsonEncode(v);

Future<Map<String, Object?>> _savedNow() async {
  final prefs = await SharedPreferences.getInstance();
  return jsonDecode(prefs.getString(RemoteConfigStore.prefsKey) ?? '{}') as Map<String, Object?>;
}

void main() {
  group('기기에 둔 원격 설정', () {
    test('모르는 키는 버리고 깨진 값은 기본값으로', () async {
      SharedPreferences.setMockInitialValues({
        RemoteConfigStore.prefsKey: _stored({'trial_days': 7, 'ghost_key': 1}),
      });
      final store = RemoteConfigStore(await SharedPreferences.getInstance());
      expect(store.load(), {'trial_days': 7});

      SharedPreferences.setMockInitialValues({RemoteConfigStore.prefsKey: '{not json'});
      expect(RemoteConfigStore(await SharedPreferences.getInstance()).load(), isEmpty);
    });
  });

  testWidgets('켤 때 저장해 둔 값을 쓰고, 형식이 틀린 값은 기본값', (tester) async {
    final app = TestApp(
      extraPrefs: {
        RemoteConfigStore.prefsKey: _stored({
          'filter_name_toast_ms': 1500,
          'trial_days': 'seven',
          'paywall_variant': 'b',
        }),
      },
    );
    await app.pump(tester);
    final rc = app.container.read(remoteConfigProvider);
    expect(rc.filterNameToastMs, 1500);
    expect(rc.paywallVariant, 'b');
    expect(rc.trialDays, 3, reason: '형식이 틀리면 생성 기본값');
  });

  testWidgets('서버에서 받은 값은 저장만 하고 다음 실행부터 쓴다', (tester) async {
    final api = FakeAiApi()..config = {'paywall_variant': 'b', 'ghost_key': true};
    final app = TestApp(aiApi: api);
    await app.pump(tester);
    await tester.pumpAndSettle();
    expect(api.configFetches, 1, reason: '켤 때 한 번');
    expect(await _savedNow(), {'paywall_variant': 'b'});
    expect(
      app.container.read(remoteConfigProvider).paywallVariant,
      'a',
      reason: '쓰는 도중 결제 화면 모양이 바뀌지 않게',
    );
  });

  testWidgets('서버에서 지운 값은 다음 실행부터 기본값으로 돌아간다', (tester) async {
    final api = FakeAiApi()..config = {};
    final app = TestApp(
      aiApi: api,
      extraPrefs: {
        RemoteConfigStore.prefsKey: _stored({'paywall_variant': 'b'}),
      },
    );
    await app.pump(tester);
    await tester.pumpAndSettle();
    expect(app.container.read(remoteConfigProvider).paywallVariant, 'b');
    expect(await _savedNow(), isEmpty);
  });

  testWidgets('받기에 실패하면 저장해 둔 값을 그대로 둔다', (tester) async {
    final api = FakeAiApi()..config = null;
    final app = TestApp(
      aiApi: api,
      extraPrefs: {
        RemoteConfigStore.prefsKey: _stored({'paywall_variant': 'b'}),
      },
    );
    await app.pump(tester);
    await tester.pumpAndSettle();
    expect(api.configFetches, 1);
    expect(await _savedNow(), {'paywall_variant': 'b'});
  });

  testWidgets('서버 주소가 없는 빌드는 묻지 않는다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    await tester.pumpAndSettle();
    expect(await _savedNow(), isEmpty);
  });
}
