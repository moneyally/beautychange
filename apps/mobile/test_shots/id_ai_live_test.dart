// 증명사진 AI 를 진짜 서버까지 한 번 (전체 시험에 안 들어감). LIVE_API 가 진짜 GPT 로 이어져 있으면 돈이 나간다.
//   LIVE_API=http://127.0.0.1:8099 VISION='<python> <vision.py>' flutter test test_shots/id_ai_live_test.dart --update-goldens
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';

class _Token implements TokenStore {
  @override
  String? token;
  @override
  Future<void> save(String t) async => token = t;
  @override
  Future<void> clear() async => token = null;
}

FaceGeometry _geom(Map<String, dynamic> g) {
  List<Offset> p(String k) => [
    for (final v in (g[k] as List? ?? const [])) Offset((v as List)[0] as double, v[1] as double),
  ];
  return FaceGeometry(
    oval: p('oval'),
    leftEye: p('leftEye'),
    rightEye: p('rightEye'),
    mouth: p('mouth'),
    upperLip: p('upperLip'),
    leftBrow: p('leftBrow'),
    rightBrow: p('rightBrow'),
    noseBottom: p('noseBottom'),
    leftCheek: p('leftCheek'),
    rightCheek: p('rightCheek'),
    innerUpperLip: p('innerUpperLip'),
    innerLowerLip: p('innerLowerLip'),
    leftBrowBottom: p('leftBrowBottom'),
    rightBrowBottom: p('rightBrowBottom'),
  );
}

/// 폰의 ML Kit 대역: 지금 보는 사진의 답을 밖에서 뽑아 넣는다.
class _Vision implements FaceLocator, PersonSegmenter {
  List<FaceGeometry> faces = const [];
  PersonMask? mask;

  Future<void> look(String path) async {
    final out = '${Directory.systemTemp.path}/vision_${path.hashCode}.json';
    final cmd = Platform.environment['VISION']!.split(' ');
    final r = await Process.run(cmd.first, [...cmd.skip(1), path, out]);
    if (r.exitCode != 0) throw StateError('${r.stderr}');
    final j = jsonDecode(File(out).readAsStringSync()) as Map<String, dynamic>;
    faces = [
      for (final f in (j['face'] as Map)['faces'] as List)
        _geom((f as Map)['geom'] as Map<String, dynamic>),
    ];
    mask = PersonMask(256, 256, Uint8List.fromList((j['mask'] as List).cast<int>()));
    // 눈 확인용 출력.
    // ignore: avoid_print
    print(
      '얼굴 ${[for (final f in (j['face'] as Map)['faces'] as List) '좌우 ${(f as Map)['yaw']} 기움 ${f['roll']} 위아래 ${f['pitch']}']}',
    );
  }

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
  @override
  Future<PersonMask?> segment(ui.Image upright) async => mask;
}

void main() {
  final base = Platform.environment['LIVE_API'];
  testWidgets('이력서 → 이미지 생성하기 → 진짜 서버 → 크기 맞추기 → 저장', skip: base == null, (tester) async {
    HttpOverrides.global = null;
    Future<void> font(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(Future.syncValue(ByteData.sublistView(File(f).readAsBytesSync())));
      }
      await loader.load();
    }

    await font('MaterialIcons', [
      '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await font('Pretendard', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Pretendard-$w.otf',
    ]);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);

    // 고개가 12도 기운 가상 인물 (앱에 든 견본).
    final file = File('assets/ai_covers/studio_profile.webp').absolute.path;
    final vision = _Vision();
    await tester.runAsync(() => vision.look(file));
    Directory('/fake/exports').createSync(recursive: true);

    final http = HttpClient();
    final app = TestApp(
      settings: const AppSettings(
        onboardingDone: true,
        birthYear: 1998,
        language: 'ko',
        themeMode: AppThemeMode.light,
      ),
      faceLocator: vision,
      aiApi: HttpAiApi(Uri.parse(base!), _Token(), client: http),
      extraOverrides: [personSegmenterProvider.overrideWithValue(vision)],
    );
    Future<void> until(String what, bool Function() ok, {int sec = 30}) async {
      for (var i = 0; i < sec * 10 && !ok(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(ok(), isTrue, reason: what);
    }

    Future<void> still([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> shot(String name) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('out/live_$name.png'));
    bool has(Finder f) => f.evaluate().isNotEmpty;

    await app.pump(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    app.router.go(Routes.idPhotoWith(spec: 'resume_3x4', source: file));
    await until('맞추기 화면', () => has(find.byKey(const ValueKey('idPhoto.preview'))));
    await still();
    await shot('1_edit');
    await tester.ensureVisible(find.byKey(const ValueKey('idPhoto.aiMake')));
    await still(4);
    await tester.tap(find.byKey(const ValueKey('idPhoto.aiMake')));
    await still(20);
    await shot('2_make');
    await app.container.read(aiConsentProvider.notifier).set(on: true);
    // 앱의 만들기 단추를 한 번만 누른다.
    await tester.tap(find.byType(FilledButton).last);
    final watch = Stopwatch()..start();
    await until('대화 칸', () => app.container.read(aiThreadProvider).isNotEmpty);
    await still(6);
    await shot('3_wait');
    final id = app.container.read(aiThreadProvider).single.id;
    final toId = find.byKey(ValueKey('ai.turn.idPhoto.$id'));
    await until('결과', () => has(toId), sec: 200);
    // 눈 확인용 출력.
    // ignore: avoid_print
    print('만드는 데 ${watch.elapsed.inSeconds}초');
    final path = app.container.read(aiHistoryProvider).first.paths.single;
    await still(40);
    await shot('4_result');
    await tester.runAsync(() => vision.look(path));
    File(path).copySync('test_shots/out/live_gpt.png');
    await tester.ensureVisible(toId);
    await tester.tap(toId);
    await until('크기 맞추기', () => has(find.byKey(const ValueKey('idPhoto.preview'))));
    await still();
    await shot('5_fit');
    await tester.tap(find.byKey(const ValueKey('idPhoto.save')));
    await until('저장', () => app.media.saved.isNotEmpty);
    await still(4);
    await shot('6_saved');
    // 눈 확인용 출력.
    // ignore: avoid_print
    print('저장 ${app.media.saved}');
    for (final f in Directory('/fake/exports').listSync().whereType<File>()) {
      f.copySync('test_shots/out/live_final.jpg');
    }
    http.close(force: true);
  }, timeout: const Timeout(Duration(minutes: 8)));
}
