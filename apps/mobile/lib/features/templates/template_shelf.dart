import 'dart:async';

import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 템플릿 탭의 한 칸 열쇠: AI 템플릿은 `ai:<id>`, 필터는 `f:<id>` (같은 낱말이 겹치지 않게).
String aiKey(String id) => 'ai:$id';
String filterKey(String id) => 'f:$id';

/// 기기에 남기는 템플릿 즐겨찾기(AI)와 최근 쓴 것(AI·필터). 필터 즐겨찾기는 카메라 ☆ 와 같은
/// [AppSettings.favoriteFilters] 를 쓴다 — 어디서 별을 눌러도 같은 별.
@immutable
class TemplateShelfState {
  const new({this.favorites = const [], this.recent = const []});

  /// AI 템플릿 즐겨찾기 (`ai:<id>`, 최근에 넣은 것 먼저).
  final List<String> favorites;

  /// 최근 '사용'을 누른 것 (열쇠, 최근 것 먼저, [TemplateShelf.recentMax] 개까지).
  final List<String> recent;
}

class TemplateShelf extends Notifier<TemplateShelfState> {
  static const favKey = 'templates.fav.v1';
  static const recentKey = 'templates.recent.v1';
  static const recentMax = 24;

  @override
  TemplateShelfState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return TemplateShelfState(
      favorites: prefs.getStringList(favKey) ?? const [],
      recent: prefs.getStringList(recentKey) ?? const [],
    );
  }

  /// 별 상태. 필터는 앱 설정의 필터 즐겨찾기.
  bool isFavorite(String key) => key.startsWith('f:')
      ? ref.read(appSettingsProvider).favoriteFilters.contains(key.substring(2))
      : state.favorites.contains(key);

  void toggleFavorite(String key) {
    if (key.startsWith('f:')) {
      ref.read(appSettingsProvider.notifier).toggleFavorite(key.substring(2));
      ref.notifyListeners();
      return;
    }
    final favs = [...state.favorites];
    favs.contains(key) ? favs.remove(key) : favs.insert(0, key);
    state = TemplateShelfState(favorites: favs, recent: state.recent);
    unawaited(ref.read(sharedPreferencesProvider).setStringList(favKey, favs));
  }

  /// '사용'을 눌렀을 때. 맨 앞으로, 상한을 넘으면 오래된 것부터 버린다.
  void used(String key) {
    final recent = [key, ...state.recent.where((k) => k != key)].take(recentMax).toList();
    state = TemplateShelfState(favorites: state.favorites, recent: recent);
    unawaited(ref.read(sharedPreferencesProvider).setStringList(recentKey, recent));
  }
}

final templateShelfProvider = NotifierProvider<TemplateShelf, TemplateShelfState>(
  TemplateShelf.new,
);
