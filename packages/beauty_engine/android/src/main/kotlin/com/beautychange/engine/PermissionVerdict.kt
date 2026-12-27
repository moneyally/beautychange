package com.beautychange.engine

/**
 * 권한 '다시 묻지 않음'(영구 거부) 판정. 안드로이드 API 를 부르지 않는 순수 규칙이라 JVM 에서 시험한다.
 *
 * Android 는 영구 거부를 직접 알려주지 않는다. 공식 문서: '거부'를 두 번 누르면 더 이상 시스템 창이 뜨지 않는다
 * (developer.android.com/training/permissions/requesting). 그래서 shouldShowRequestPermissionRationale(이하 '설명')을
 * 요청 앞뒤로 보고, **사용자가 실제로 거부한 적이 있는지**만 기록한다 (Baseflow permission_handler 와 같은 규칙, MIT).
 *
 * 예전 판정(알려진 버그 5)은 '요청한 적 있음'을 허용·창 닫기에도 적어서, 창을 그냥 닫았거나 허용 뒤 설정에서 끈 사람을
 * 영구 거부로 보고 시스템 창을 다시 띄우지 않았다. 그 기록이 백업으로 새 폰에 따라가 한 번도 안 물은 권한도 막혔다.
 */
internal object PermissionVerdict {
    enum class Result { DENIED, PERMANENTLY_DENIED }

    /** 사람이 창을 보고 누르는 데 걸리는 최소 시간. 시스템이 창 없이 거절하면 이보다 훨씬 빨리 돌아온다. */
    const val PROMPT_MIN_MS = 500L

    /** 시스템 창 결과와, 그 뒤 '거부한 적 있음' 기록을 어떻게 둘지. */
    data class AfterRequest(val result: Result, val deniedBefore: Boolean)

    /**
     * 시스템 창이 닫혔는데 허용되지 않았을 때 (허용이면 기록을 지우고 이 규칙은 안 탄다).
     * [rationaleBefore] 요청 바로 전 설명, [rationaleAfter] 결과를 받은 뒤 설명, [deniedBefore] 지금까지 기록,
     * [prompted] 시스템 창이 실제로 떴는지 (결과가 [PROMPT_MIN_MS] 넘게 걸렸으면 사람이 창을 본 것).
     *
     * 결과 약속: PERMANENTLY_DENIED 는 **시스템이 창 없이 거절했을 때만** — 앱이 바로 설정 안내를 띄운다.
     * 사용자가 창에서 방금 거부했으면(두 번째 거부 포함) DENIED — 방금 거부한 사람에게 설정 안내를 또 띄우지 않는다.
     * 두 번째 거부는 기록이 남아 다음 [status] 가 영구 거부로 본다.
     *
     * 창을 실제로 띄웠는지 재는 이유 (AOSP PermissionController 확인 2026-12-22): 새 폰으로 복원하면 시스템은
     * '다시 묻지 않음'(USER_FIXED)을 복원하는데 우리 기록(백업 안 되는 폴더)은 없다 → 설명 false·기록 없음이
     * '첫 창을 그냥 닫음'과 똑같이 보인다. 차이는 창이 떴는지뿐이다.
     */
    fun afterRequest(
        rationaleBefore: Boolean,
        rationaleAfter: Boolean,
        deniedBefore: Boolean,
        prompted: Boolean,
    ): AfterRequest = when {
        // 거부했지만 다시 물어볼 수 있다 (첫 거부).
        rationaleAfter -> AfterRequest(Result.DENIED, deniedBefore = true)
        // 창이 안 떴다 = 시스템이 이미 막아 두었다 (두 번 거부했거나 새 폰에 복원된 '다시 묻지 않음').
        !prompted -> AfterRequest(Result.PERMANENTLY_DENIED, deniedBefore = true)
        // 물어볼 수 있던 상태에서 창을 보고 또 거부 = 두 번째 거부. 이번엔 '방금 거부', 다음 상태부터 영구 거부.
        rationaleBefore -> AfterRequest(Result.DENIED, deniedBefore = true)
        // 창이 떴는데 고르지 않고 닫았다 (뒤로·바깥 누름). 거부로 치지 않고 기록도 그대로.
        else -> AfterRequest(Result.DENIED, deniedBefore = deniedBefore)
    }

    /**
     * 묻지 않고 지금 상태만 볼 때 (허용이 아닐 때). [rationale] 이 null 이면 화면이 없어 설명을 알 수 없다 → 물어볼 수 있다고 본다
     * (영구 거부로 잘못 보면 권한 창이 영영 안 뜨지만, 반대로 잘못 보면 요청 결과에서 바로잡힌다).
     */
    enum class Access { FULL, PARTIAL }

    /**
     * 지금 허용 상태 (허용이 아니면 null). [partial] 은 '선택한 사진만' 권한 이름 (Android 14+ 사진에서만 [names] 에 들어 있다).
     *
     * 전체 = [partial] 을 뺀 나머지가 다 허용 — 공식 순서대로 READ_MEDIA_IMAGES 하나면 전체다
     * (developer.android.com/about/versions/14/changes/partial-photo-video-access, 2026-12-27 확인).
     * 예전엔 '선택한 사진만'까지 다 켜져야 전체로 봐서, Android 14 로 올린 폰(READ_MEDIA_IMAGES 만 남음)에서
     * 다 허용해도 권한 없음으로 보고 시스템 사진 창을 띄웠다 (흉내 폰 시험으로 찾음).
     */
    fun access(names: List<String>, granted: (String) -> Boolean, partial: String): Access? {
        val full = names.filter { it != partial }
        return when {
            full.isNotEmpty() && full.all(granted) -> Access.FULL
            partial in names && granted(partial) -> Access.PARTIAL
            else -> null
        }
    }

    fun status(rationale: Boolean?, deniedBefore: Boolean): Result = when {
        rationale == null || rationale -> Result.DENIED
        deniedBefore -> Result.PERMANENTLY_DENIED
        else -> Result.DENIED
    }
}
