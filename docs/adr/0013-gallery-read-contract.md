# 0013. 카메라 사진 격자: 보관함 읽기 채널은 경로만 주고받는다

- 상태: 채택 (2026-12-20)

## 맥락

카메라 왼쪽 아래에 최근 사진을 띄우고, 누르면 아래에서 사진 격자가 올라오게 한다(오너 요청). 그러려면 앱이 사진 보관함을 직접 읽어야 한다. 시스템 사진 선택기만으로는 썸네일을 미리 띄울 수 없다.

## 결정

- 엔진 계약에 `GalleryHostApi`(recent·thumbnail·exportOriginal)를 더한다. **픽셀은 채널로 넘기지 않는다**는 규칙대로 썸네일·원본은 네이티브가 캐시 폴더에 파일로 만들고 경로만 준다.
- 사진 읽기 권한(photosFull)은 **버튼을 처음 누를 때 한 번만** 사전 안내를 거쳐 묻는다. '나중에'를 고르면 다음부터는 묻지 않고 시스템 사진 선택기로 간다(권한 없이 된다).
- '선택한 사진만'(iOS limited·Android 14 이상 user-selected)이면 허용한 사진만 보이고, 격자 위에 그 사실과 '앨범에서 고르기'를 둔다.
- 편집으로 넘어갈 때 카메라를 놓고 돌아오면 다시 켠다.

## 결과

- Android `GalleryHost.kt`(MediaStore, loadThumbnail), iOS `GalleryHost.swift`(PhotoKit, PHCachingImageManager). 이 환경에서 네이티브 빌드는 못 해서 실제 기기 확인이 남았다.
- 썸네일 캐시(`gallery_thumbs`)는 OS 캐시 정리에 맡기고, 원본 복사본(`gallery_pick`)은 하루 지나면 지운다.
