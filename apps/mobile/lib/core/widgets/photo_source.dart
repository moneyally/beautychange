import 'package:image_picker/image_picker.dart';

/// 시스템 사진 선택기(Android Photo Picker, iOS PHPicker)로 한 장 고른다. 권한이 필요 없다 (설계서 5.2).
Future<String?> pickPhotoFromSystem() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    requestFullMetadata: false,
  );
  return file?.path;
}
