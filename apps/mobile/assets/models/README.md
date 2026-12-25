# face_parts.tflite

- 원본: MediaPipe SelfieMulticlass 256×256 (Google, Apache-2.0)
  https://storage.googleapis.com/mediapipe-models/image_segmenter/selfie_multiclass_256x256/float32/latest/selfie_multiclass_256x256.tflite
- 바꾼 것: 무게만 8비트로 (`ai_edge_quantizer` 의 `recipe.weight_only_wi8_afp32()`). 16.4MB → 4.4MB.
  사람 사진 27장에서 원본과 같은 칸 98.7%(가장 나쁜 장 94.6%), 속도 같음.
- 답: 배경·머리카락·몸 살·얼굴 살·옷·기타 (칸마다 점수 6개, 합 1 로 바꿔 쓴다 — `lib/features/editor/face_parts.dart`).
