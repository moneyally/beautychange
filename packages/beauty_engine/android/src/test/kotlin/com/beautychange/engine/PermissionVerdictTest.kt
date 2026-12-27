package com.beautychange.engine

import com.beautychange.engine.PermissionVerdict.Result.DENIED
import com.beautychange.engine.PermissionVerdict.Result.PERMANENTLY_DENIED
import org.junit.Assert.assertEquals
import org.junit.Test

/** 알려진 버그 5: 안드로이드 '영구 거부' 오판. 시나리오 이름은 사용자가 실제로 한 일 (AOSP 동작 근거는 PermissionVerdict 주석). */
class PermissionVerdictTest {
    private fun after(before: Boolean, after: Boolean, denied: Boolean, prompted: Boolean = true) =
        PermissionVerdict.afterRequest(
            rationaleBefore = before,
            rationaleAfter = after,
            deniedBefore = denied,
            prompted = prompted,
        )

    @Test fun 처음_뜬_창을_그냥_닫으면_거부로_치지_않고_다음에_또_묻는다() {
        val r = after(before = false, after = false, denied = false)
        assertEquals(DENIED, r.result)
        assertEquals(false, r.deniedBefore)
        assertEquals(DENIED, PermissionVerdict.status(rationale = false, deniedBefore = r.deniedBefore))
    }

    @Test fun 처음_거부하면_다시_물어볼_수_있다() {
        val r = after(before = false, after = true, denied = false)
        assertEquals(DENIED, r.result)
        assertEquals(true, r.deniedBefore)
        assertEquals(DENIED, PermissionVerdict.status(rationale = true, deniedBefore = true))
    }

    @Test fun 두_번째_거부는_방금_거부로_돌려주고_다음_상태부터_영구_거부() {
        val r = after(before = true, after = false, denied = true)
        assertEquals(DENIED, r.result)
        assertEquals(true, r.deniedBefore)
        assertEquals(PERMANENTLY_DENIED, PermissionVerdict.status(rationale = false, deniedBefore = r.deniedBefore))
    }

    @Test fun 창_없이_바로_거절되면_영구_거부() {
        assertEquals(PERMANENTLY_DENIED, after(before = false, after = false, denied = true, prompted = false).result)
    }

    @Test fun 새_폰에_복원된_다시_묻지_않음은_기록이_없어도_영구_거부() {
        // 시스템은 USER_FIXED 를 복원하고 우리 기록(백업 안 되는 폴더)은 없다 → 창이 안 뜬 것으로만 안다.
        val r = after(before = false, after = false, denied = false, prompted = false)
        assertEquals(PERMANENTLY_DENIED, r.result)
        assertEquals(true, r.deniedBefore)
    }

    @Test fun 설정에서_매번_묻기로_바꾼_뒤_뜬_창을_닫으면_기록은_그대로() {
        val r = after(before = false, after = false, denied = true, prompted = true)
        assertEquals(DENIED, r.result)
        assertEquals(true, r.deniedBefore)
    }

    @Test fun 거부한_적_없는_새_설치는_설명이_없어도_묻는다() {
        assertEquals(DENIED, PermissionVerdict.status(rationale = false, deniedBefore = false))
    }

    @Test fun 화면이_없어_설명을_모르면_물어볼_수_있다고_본다() {
        assertEquals(DENIED, PermissionVerdict.status(rationale = null, deniedBefore = true))
    }

    // 사진 권한 상태 (Android 14+ 는 '선택한 사진만' 권한이 표에 같이 있다).
    private val images = "android.permission.READ_MEDIA_IMAGES"
    private val picked = "android.permission.READ_MEDIA_VISUAL_USER_SELECTED"
    private fun access(names: List<String>, vararg on: String) =
        PermissionVerdict.access(names, { it in on }, picked)

    @Test fun 사진_전체_권한만_있어도_전체다_안드로이드_14로_올린_폰() {
        assertEquals(PermissionVerdict.Access.FULL, access(listOf(images, picked), images))
        assertEquals(PermissionVerdict.Access.FULL, access(listOf(images, picked), images, picked))
    }

    @Test fun 선택한_사진만_허용이면_일부_둘_다_없으면_없음() {
        assertEquals(PermissionVerdict.Access.PARTIAL, access(listOf(images, picked), picked))
        assertEquals(null, access(listOf(images, picked)))
        // 13 이하 표에는 '선택한 사진만'이 없다.
        assertEquals(PermissionVerdict.Access.FULL, access(listOf(images), images))
        assertEquals(null, access(listOf(images), picked))
    }

    @Test fun 사진이_아닌_권한은_전부_허용이어야_허용() {
        val cam = "android.permission.CAMERA"
        assertEquals(PermissionVerdict.Access.FULL, access(listOf(cam), cam))
        assertEquals(null, access(listOf(cam)))
        assertEquals(null, access(emptyList(), picked))
    }
}
