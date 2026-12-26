# 덜어 내기(R8)에서 지킬 것. 출시 방식으로 구울 때만 쓰인다 — 확인은 tool/device/try_walk.py (Actions android_app).
#
# 얼굴·사람 찾기(ML Kit)는 부품을 이름으로 찾아 빈 생성자로 만든다. 새 R8 은 클래스를 지켜도 생성자는 지키지 않아서
# 부품에 딸린 규칙(-keep class * implements ...ComponentRegistrar)만으로는 잘려 나가고, 얼굴을 하나도 못 찾는다.
# https://r8.googlesource.com/r8/+/refs/heads/main/compatibility-faq.md
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
