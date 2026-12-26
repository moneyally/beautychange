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
