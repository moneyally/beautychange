/// 뷰티체인지 SSOT 도구.
library;

import 'package:bc_tool/src/ai_templates.dart';
import 'package:bc_tool/src/cameras.dart';
import 'package:bc_tool/src/collages.dart';
import 'package:bc_tool/src/decor.dart';
import 'package:bc_tool/src/gen/app_gen.dart';
import 'package:bc_tool/src/gen/edit_core_gen.dart';
import 'package:bc_tool/src/gen/legal_gen.dart';
import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/gen/platform_gen.dart';
import 'package:bc_tool/src/id_photos.dart';
import 'package:bc_tool/src/samples.dart';
import 'package:bc_tool/src/ssot.dart';

export 'src/ai_templates.dart';
export 'src/cameras.dart';
export 'src/check/checks.dart';
export 'src/collages.dart';
export 'src/decor.dart';
export 'src/filter_push.dart';
export 'src/gen/legal_gen.dart';
export 'src/gen/output.dart';
export 'src/id_photos.dart';
export 'src/lut/lut3d.dart';
export 'src/lut/lut_commands.dart';
export 'src/lut/recipe.dart';
export 'src/lut/verify.dart';
export 'src/promises.dart';
export 'src/repo.dart';
export 'src/samples.dart';
export 'src/ssot.dart';

/// 모든 생성물.
List<GenFile> allGenerated(Ssot s) => [
  ...editCoreFiles(s),
  ...appFiles(s),
  ...platformFiles(s),
  ...legalFiles(s),
  ...aiTemplateFiles(s.aiTemplates),
  ...idPhotoFiles(s.idPhotos),
  ...decorFiles(s.decor),
  ...collageFiles(s.collages),
  ...sampleFiles(s.samples),
  ...cameraFiles(s.cameras),
];
