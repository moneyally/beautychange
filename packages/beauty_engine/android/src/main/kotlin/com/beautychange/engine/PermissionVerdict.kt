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

    /** 시스템 창 결과와, 그 뒤 '거부한 적 있음' 기록을 어떻게 둘지. */
    data class AfterRequest(val result: Result, val deniedBefore: Boolean)

    /**
     * 시스템 창이 닫혔는데 허용되지 않았을 때 (허용이면 기록을 지우고 이 규칙은 안 탄다).
     * [rationaleBefore] 요청 바로 전 설명, [rationaleAfter] 결과를 받은 뒤 설명, [deniedBefore] 지금까지 기록.
     */
    fun afterRequest(
        rationaleBefore: Boolean,
        rationaleAfter: Boolean,
        deniedBefore: Boolean,
    ): AfterRequest = when {
        // 거부했지만 다시 물어볼 수 있다 (첫 거부).
        rationaleAfter -> AfterRequest(Result.DENIED, deniedBefore = true)
        // 물어볼 수 있던 상태에서 또 거부 = 두 번째 거부 → 이제 시스템 창이 안 뜬다.
        rationaleBefore -> AfterRequest(Result.PERMANENTLY_DENIED, deniedBefore = true)
        // 거부한 적이 있고 설명도 없다 = 시스템이 창 없이 바로 거절했다.
        deniedBefore -> AfterRequest(Result.PERMANENTLY_DENIED, deniedBefore = true)
        // 처음 뜬 창을 고르지 않고 닫았다 (뒤로·바깥 누름). 거부로 치지 않는다.
        else -> AfterRequest(Result.DENIED, deniedBefore = false)
    }

    /**
     * 묻지 않고 지금 상태만 볼 때 (허용이 아닐 때). [rationale] 이 null 이면 화면이 없어 설명을 알 수 없다 → 물어볼 수 있다고 본다
     * (영구 거부로 잘못 보면 권한 창이 영영 안 뜨지만, 반대로 잘못 보면 요청 결과에서 바로잡힌다).
     */
    fun status(rationale: Boolean?, deniedBefore: Boolean): Result = when {
        rationale == null || rationale -> Result.DENIED
        deniedBefore -> Result.PERMANENTLY_DENIED
        else -> Result.DENIED
    }
}
