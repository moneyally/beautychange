import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/camera/photo_grid_sheet.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 사진 읽기 사전 안내를 한 번 보여 줬는지. 다음부터는 묻지 않고 시스템 선택기로 간다 (ADR 0013).
const galleryPromptedKey = 'camera.gallery_prompted.v1';

/// 사진 고르기 한 곳 (카메라 왼쪽 아래·AI 템플릿 사진 칸).
///
/// 사진 읽기 권한이 있으면 아래에서 올라오는 격자([max] 장까지 번호 붙여 고르기),
/// 없으면 시스템 사진 선택기(역시 [max] 장까지). 권한은 처음 한 번만 묻는다.
/// [oneFirst] 면 격자가 한 장 고르기로 시작하고(누르면 바로), '여러 장'을 켜야 [max] 장까지.
/// 고른 순서대로 편집용 원본 경로. 아무것도 안 골랐거나 못 가져왔으면 빈 목록.
Future<List<String>> pickPhotos(
  BuildContext context,
  WidgetRef ref, {
  int max = 1,
  bool oneFirst = false,
  VoidCallback? onAccessChanged,
}) async {
  var access = await ref.read(permissionGatewayProvider).status(PermissionKind.photosFull);
  if (!context.mounted) return const [];
  final prefs = ref.read(sharedPreferencesProvider);
  if (access == PermissionState.denied && !(prefs.getBool(galleryPromptedKey) ?? false)) {
    await prefs.setBool(galleryPromptedKey, true);
    if (!context.mounted) return const [];
    access = await ensurePermission(context, ref, PermissionKind.photosFull);
    onAccessChanged?.call();
    if (!context.mounted) return const [];
  }
  Future<List<String>> system({bool one = false}) async {
    if (max > 1 && !one) return await ref.read(systemPhotosPickerProvider)(max);
    final path = await ref.read(systemPhotoPickerProvider)();
    return path == null ? const [] : [path];
  }

  if (!access.usable) return await system();
  final pick = await showPhotoGridSheet(
    context,
    limited: access == PermissionState.limited,
    maxSelect: max,
    oneFirst: oneFirst,
  );
  if (!context.mounted) return const [];
  final assets = switch (pick) {
    null => const <PhotoAsset>[],
    PickFromAlbum() => null,
    PickedAsset(:final asset) => [asset],
    PickedAssets(:final assets) => assets,
  };
  if (assets == null) return await system(one: pick is PickFromAlbum && pick.one);
  final gallery = ref.read(photoGalleryProvider);
  final paths = <String>[];
  try {
    for (final a in assets) {
      paths.add(await gallery.exportOriginal(a.id));
    }
  } on EngineException {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).galleryOpenFailedToast)));
    }
    return const [];
  }
  return paths;
}
