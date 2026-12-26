# 구도 도우미 모델 가르치기 (ADR 0067)

앱에 든 `apps/mobile/assets/models/view_aim.tflite` 를 다시 만드는 길. 사진은 저장소에 넣지 않는다.

```bash
pip install torch ai-edge-litert pyarrow pillow flatbuffers   # CPU 로 충분
# 1. https://huggingface.co/datasets/Spawning/PD3M 의 metadata/pd3m.00~07.parquet 을 m00~m07.parquet 으로 받아 둔다
python pick.py          # 쓸 사진 고르기 (위키미디어 공용 · CC0 만) → list.json
python get.py           # 긴 변 448 로 받기 → img/
# 2. MediaPipe Image Embedder (mobilenet_v3_small, float32) 를 emb.tflite 로 받아 둔다
python cut.py           # 끝 두 층에서 자른 눈 → eye.tflite
python aim.py 16 aim.pt # 가르치기 (4코어 30분쯤)
python bake.py eye.tflite aim.pt view_aim.tflite   # 한 덩어리로 굽고 답이 같은지 확인
python judge.py view_aim.tflite                     # 안 배운 사진으로 재기
```

`list.json` 의 사람 사진이 절반쯤 돼야 셀카를 잘 본다.
바꾸면 `ViewGuide.worth` 를 judge 가 알려 주는 숫자로 다시 정하고, `test_shots/guide_shot_test.dart` 로 눈으로 본다.
