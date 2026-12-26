import 'dart:async';
import 'dart:convert';

import 'package:beautychange/core/state/providers.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 화면 밝기: 기기 설정을 따르거나 밝게·어둡게 고정.
enum AppThemeMode { system, light, dark }

/// 기기에 남기는 사용자 설정 (설계서 4.3·8장·16.2). 계정과 무관하게 기기마다 따로 둔다.
@immutable
class AppSettings {
  const new({
    this.onboardingDone = false,
    this.birthYear,
    this.quietCapture = false,
    this.shutterHintSeen = false,
    this.mirrorFront = true,
    this.saveOriginal = false,
    this.retouchedLabel = false,
    this.keepLocation = false,
    this.favoriteFilters = const [],
    this.myLooks = const [],
    this.myStickers = const [],
    this.intensities = const {},
    this.beautyOn = true,
    this.cameraGrid = false,
    this.cameraGuide = false,
    this.cameraBeauty = const {},
    this.themeMode = AppThemeMode.system,
    this.language = '',
    this.launchFilmSeen = false,
    this.micAsked = false,
    this.videoTried = false,
  });

  factory fromJson(Map<String, Object?> j) {
    bool b(String k, bool d) => j[k] is bool ? j[k]! as bool : d;
    return AppSettings(
      onboardingDone: b('onboardingDone', false),
      birthYear: j['birthYear'] is int ? j['birthYear']! as int : null,
      quietCapture: b('quietCapture', false),
      shutterHintSeen: b('shutterHintSeen', false),
      mirrorFront: b('mirrorFront', true),
      saveOriginal: b('saveOriginal', false),
      retouchedLabel: b('retouchedLabel', false),
      keepLocation: b('keepLocation', false),
      favoriteFilters: [
        for (final v in (j['favoriteFilters'] as List<Object?>? ?? const []))
          if (v is String) v,
      ],
      myLooks: [
        for (final v in (j['myLooks'] as List<Object?>? ?? const []))
          if (v is String) v,
      ],
      myStickers: [
        for (final v in (j['myStickers'] as List<Object?>? ?? const []))
          if (v is String) v,
      ],
      intensities: {
        for (final e in (j['intensities'] as Map<String, Object?>? ?? const {}).entries)
          if (e.value is int) e.key: e.value! as int,
      },
      beautyOn: b('beautyOn', true),
      cameraGrid: b('cameraGrid', false),
      cameraGuide: b('cameraGuide', false),
      cameraBeauty: {
        for (final e in (j['cameraBeauty'] as Map<String, Object?>? ?? const {}).entries)
          if (e.value is int) e.key: e.value! as int,
      },
      themeMode: AppThemeMode.values.asNameMap()[j['themeMode']] ?? AppThemeMode.system,
      language: j['language'] is String ? j['language']! as String : '',
      launchFilmSeen: b('launchFilmSeen', false),
      micAsked: b('micAsked', false),
      videoTried: b('videoTried', false),
    );
  }

  final bool onboardingDone;

  /// 출시 기념 필름 창을 보았다 (한 번만 뜬다).
  final bool launchFilmSeen;

  /// 동영상 소리를 위해 마이크를 물어봤다. 거절했으면 다시 묻지 않고 소리 없이 찍는다.
  final bool micAsked;

  /// 동영상을 한 번 찍어 봤다 ('꾹 누르면 동영상' 안내를 거둔다).
  final bool videoTried;

  /// 태어난 해. 나이대 판단에만 쓰고 서버로 보내지 않는다.
  final int? birthYear;

  /// 소리 끔: 장면을 그대로 저장해 셔터음이 없다. 대신 화면 크기라 화질이 낮다 (ADR 0073).
  /// 기본은 꺼짐 = 기기 사진(가장 큰 화소). 기기·지역 규정에 따라 셔터음이 날 수 있다 — 우회하지 않는다.
  final bool quietCapture;

  /// '셔터음이 날 수 있어요' 안내를 카메라에서 한 번 보여 줬나.
  final bool shutterHintSeen;
  final bool mirrorFront;
  final bool saveOriginal;
  final bool retouchedLabel;

  /// 기본값 false: 저장본에서 위치 메타데이터를 지운다.
  final bool keepLocation;
  final List<String> favoriteFilters;

  /// 사진에서 따라 한 색감 (필터 id 꼴, 새 것부터 — ADR 0054).
  final List<String> myLooks;

  /// 내 사진에서 오려 낸 스티커 (새 것부터 — ADR 0055).
  final List<String> myStickers;

  /// FilterIntensityStore.toJson().
  final Map<String, int> intensities;
  final bool beautyOn;

  /// 카메라 구도 선(3×3).
  final bool cameraGrid;

  /// 구도 도우미 (ADR 0067). 처음엔 꺼 둔다.
  final bool cameraGuide;

  /// 카메라 보정 값 (도구 id → 주 값). 없는 도구는 도구 기본값.
  final Map<String, int> cameraBeauty;

  /// 화면 밝기 모드. 카메라는 이 값과 무관하게 늘 검정이다.
  final AppThemeMode themeMode;

  /// 앱 언어 코드 ('ko'·'en'). 빈 문자열이면 기기 언어를 따른다.
  final String language;

  /// 고른 태어난 해로 민법상 미성년(만 19세 미만, 민법 제4조)일 수 있나 — 결제 화면의 취소권 안내용.
  /// 해를 모르면(처음 화면에서 나이를 안 고른 예전 설치) 안내하지 않는다: 성인에게 미성년 안내를 띄우지 않는다(오너 2026-12-24).
  /// 해만 알아서 올해 만 19세가 되는 해에 태어난 사람은 생일 전일 수 있어 안내한다.
  bool mayBeMinor(DateTime now) {
    final y = birthYear;
    return y != null && now.year - y - 1 < 19;
  }

  /// 태어난 해만 알 때는 가장 어린 쪽(생일 전)으로 본다. 보호 기능이 꺼지는 쪽으로 틀리지 않게 한다.
  AgeBand ageBand(DateTime now) {
    final y = birthYear;
    if (y == null) return AgeBand.unknown;
    final minAge = now.year - y - 1;
    if (minAge < 14) return AgeBand.under14;
    if (minAge < 18) return AgeBand.age14to17;
    return AgeBand.adult;
  }

  AppSettings copyWith({
    bool? onboardingDone,
    bool? launchFilmSeen,
    bool? micAsked,
    bool? videoTried,
    int? birthYear,
    bool? quietCapture,
    bool? shutterHintSeen,
    bool? mirrorFront,
    bool? saveOriginal,
    bool? retouchedLabel,
    bool? keepLocation,
    List<String>? favoriteFilters,
    List<String>? myLooks,
    List<String>? myStickers,
    Map<String, int>? intensities,
    bool? beautyOn,
    bool? cameraGrid,
    bool? cameraGuide,
    Map<String, int>? cameraBeauty,
    AppThemeMode? themeMode,
    String? language,
  }) => AppSettings(
    onboardingDone: onboardingDone ?? this.onboardingDone,
    launchFilmSeen: launchFilmSeen ?? this.launchFilmSeen,
    micAsked: micAsked ?? this.micAsked,
    videoTried: videoTried ?? this.videoTried,
    birthYear: birthYear ?? this.birthYear,
    quietCapture: quietCapture ?? this.quietCapture,
    shutterHintSeen: shutterHintSeen ?? this.shutterHintSeen,
    mirrorFront: mirrorFront ?? this.mirrorFront,
    saveOriginal: saveOriginal ?? this.saveOriginal,
    retouchedLabel: retouchedLabel ?? this.retouchedLabel,
    keepLocation: keepLocation ?? this.keepLocation,
    favoriteFilters: favoriteFilters ?? this.favoriteFilters,
    myLooks: myLooks ?? this.myLooks,
    myStickers: myStickers ?? this.myStickers,
    intensities: intensities ?? this.intensities,
    beautyOn: beautyOn ?? this.beautyOn,
    cameraGrid: cameraGrid ?? this.cameraGrid,
    cameraGuide: cameraGuide ?? this.cameraGuide,
    cameraBeauty: cameraBeauty ?? this.cameraBeauty,
    themeMode: themeMode ?? this.themeMode,
    language: language ?? this.language,
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'onboardingDone': onboardingDone,
    'launchFilmSeen': launchFilmSeen,
    'micAsked': micAsked,
    'videoTried': videoTried,
    'birthYear': birthYear,
    'quietCapture': quietCapture,
    'shutterHintSeen': shutterHintSeen,
    'mirrorFront': mirrorFront,
    'saveOriginal': saveOriginal,
    'retouchedLabel': retouchedLabel,
    'keepLocation': keepLocation,
    'favoriteFilters': favoriteFilters,
    'myLooks': myLooks,
    'myStickers': myStickers,
    'intensities': intensities,
    'beautyOn': beautyOn,
    'cameraGrid': cameraGrid,
    'cameraGuide': cameraGuide,
    'cameraBeauty': cameraBeauty,
    'themeMode': themeMode.name,
    'language': language,
  };
}

class AppSettingsNotifier extends Notifier<AppSettings> {
  static const _key = 'app_settings.v1';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppSettings build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } on FormatException {
      return const AppSettings();
    }
  }

  void update(AppSettings Function(AppSettings s) change) {
    state = change(state);
    unawaited(_prefs.setString(_key, jsonEncode(state.toJson())));
  }

  void completeOnboarding() => update((s) => s.copyWith(onboardingDone: true));

  void toggleFavorite(String filterId) => update((s) {
    final favs = [...s.favoriteFilters];
    favs.contains(filterId) ? favs.remove(filterId) : favs.insert(0, filterId);
    return s.copyWith(favoriteFilters: favs);
  });

  /// 따라 한 색감 기억하기 (같은 것은 앞으로, 오래된 것부터 빠진다).
  void addLook(String id) => update(
    (s) => s.copyWith(myLooks: [id, ...s.myLooks.where((x) => x != id)].take(maxLooks).toList()),
  );

  void removeLook(String id) =>
      update((s) => s.copyWith(myLooks: [...s.myLooks.where((x) => x != id)]));

  static const maxLooks = 12;

  void addSticker(String id) => update((s) => s.copyWith(myStickers: [id, ...s.myStickers]));

  void removeSticker(String id) =>
      update((s) => s.copyWith(myStickers: [...s.myStickers.where((x) => x != id)]));
}

final appSettingsProvider = NotifierProvider<AppSettingsNotifier, AppSettings>(
  AppSettingsNotifier.new,
);

/// 지금 사용자의 정책 맥락 (나이대). 얼굴별 안경 정보는 에디터가 덧붙인다.
final policyContextProvider = Provider<PolicyContext>((ref) {
  final s = ref.watch(appSettingsProvider);
  return PolicyContext(ageBand: s.ageBand(DateTime.now()));
});
