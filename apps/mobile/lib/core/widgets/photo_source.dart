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

/// 시험에서 시스템 선택기를 가짜로 바꾸기 위한 공급자.
final systemPhotoPickerProvider = Provider<Future<String?> Function()>(
  (ref) => pickPhotoFromSystem,
);
