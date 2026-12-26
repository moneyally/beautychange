# face_parts.tflite

- 원본: MediaPipe SelfieMulticlass 256×256 (Google, Apache-2.0)
  https://storage.googleapis.com/mediapipe-models/image_segmenter/selfie_multiclass_256x256/float32/latest/selfie_multiclass_256x256.tflite
- 바꾼 것: 무게만 8비트로 (`ai_edge_quantizer` 의 `recipe.weight_only_wi8_afp32()`). 16.4MB → 4.4MB.
  사람 사진 27장에서 원본과 같은 칸 98.7%(가장 나쁜 장 94.6%), 속도 같음.
- 답: 배경·머리카락·몸 살·얼굴 살·옷·기타 (칸마다 점수 6개, 합 1 로 바꿔 쓴다 — `lib/features/editor/face_parts.dart`).

# face_find.tflite · face_mesh.tflite

- 원본: MediaPipe Face Landmarker (Google, Apache-2.0) 꾸러미 안의 두 모델을 그대로 꺼낸 것
  https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/latest/face_landmarker.task
  (꾸러미 안 이름 `face_detector.tflite`, `face_landmarks_detector.tflite`).
- face_find: 128×128 그림에서 얼굴 네모와 두 눈 자리. face_mesh: 바로 세운 얼굴 256×256 에서 표면 점 478개와 얼굴일 가능성.
- 쓰는 법: `lib/features/camera/live/mesh_net.dart`. 시험: `test/mesh_net_test.dart`.

# view_aim.tflite

- 눈: MediaPipe Image Embedder MobileNetV3-small (Google, Apache-2.0) 를 끝 두 층에서 자른 것
  https://storage.googleapis.com/mediapipe-models/image_embedder/mobilenet_v3_small/float32/latest/mobilenet_v3_small.tflite
- 머리: 우리가 가르친 것. 사진은 PD3M 목록 중 위키미디어 공용의 CC0 사진 (`tool/view_aim/README.md`, ADR 0067).
- 224×224 RGB(0~1) → 사진 찍는 사람이 가운데로 잡았을 곳이 지금 가운데에서 얼마나 떨어졌나 (가로, 세로 — 화면 크기의 몇 배).
- 쓰는 법: `lib/features/camera/guide/view_net.dart`. 시험: `test/camera_guide_test.dart`.
