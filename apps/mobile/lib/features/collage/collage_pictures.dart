import 'package:beautychange/core/widgets/picture_queue.dart';
import 'package:beautychange/features/collage/collage_maker.dart';
import 'package:edit_core/edit_core.dart';

/// 칸에 보일 그림들 (자리·크기가 바뀌어도 같은 그림을 쓴다).
class CollagePictures extends PictureQueue<CollagePhoto> {
  new(CollageMaker maker, {required super.onChanged, required super.onFailed})
    : super(
        make: (p) => maker.picture(p),
        keyOf: (p) => (p.path, p.filter, p.filter == null ? 0 : p.amount),
        pathOf: (p) => p.path,
      );
}
