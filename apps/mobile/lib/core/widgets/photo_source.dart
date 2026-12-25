import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// 시스템 사진 선택기(Android Photo Picker, iOS PHPicker)로 한 장 고른다. 권한이 필요 없다 (설계서 5.2).
Future<String?> pickPhotoFromSystem() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    requestFullMetadata: false,
  );
  return file?.path;
}

/// 시스템 사진 선택기로 [max] 장까지. 옛 선택기는 상한을 안 지킬 때가 있어 앞에서부터 자른다.
Future<List<String>> pickPhotosFromSystem(int max) async {
  final files = await ImagePicker().pickMultiImage(limit: max, requestFullMetadata: false);
  return [for (final f in files.take(max)) f.path];
}

/// 시스템 선택기로 영상 하나. 권한이 필요 없다. iPhone 은 고른 뒤 내려받느라 몇 초 걸릴 수 있다.
Future<String?> pickVideoFromSystem() async =>
    (await ImagePicker().pickVideo(source: ImageSource.gallery))?.path;

final systemVideoPickerProvider = Provider<Future<String?> Function()>(
  (ref) => pickVideoFromSystem,
);

/// 시험에서 시스템 선택기를 가짜로 바꾸기 위한 공급자.
final systemPhotoPickerProvider = Provider<Future<String?> Function()>(
  (ref) => pickPhotoFromSystem,
);

/// 여러 장 고르기 (콜라주·AI 여러 장).
final systemPhotosPickerProvider = Provider<Future<List<String>> Function(int max)>(
  (ref) => pickPhotosFromSystem,
);
