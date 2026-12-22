package com.beautychange.engine

import com.beautychange.engine.PermissionVerdict.Result.DENIED
import com.beautychange.engine.PermissionVerdict.Result.PERMANENTLY_DENIED
import org.junit.Assert.assertEquals
import org.junit.Test

/** 알려진 버그 5: 안드로이드 '영구 거부' 오판. 시나리오 이름은 사용자가 실제로 한 일. */
class PermissionVerdictTest {
    private fun after(before: Boolean, after: Boolean, denied: Boolean) =
        PermissionVerdict.afterRequest(rationaleBefore = before, rationaleAfter = after, deniedBefore = denied)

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

    @Test fun 두_번째_거부는_영구_거부다() {
        val r = after(before = true, after = false, denied = true)
        assertEquals(PERMANENTLY_DENIED, r.result)
        assertEquals(PERMANENTLY_DENIED, PermissionVerdict.status(rationale = false, deniedBefore = r.deniedBefore))
    }

    @Test fun 거부_기록이_있는데_창_없이_바로_거절되면_영구_거부다() {
        assertEquals(PERMANENTLY_DENIED, after(before = false, after = false, denied = true).result)
    }

    @Test fun 거부한_적_없는_새_설치는_설명이_없어도_묻는다() {
        // 백업에서 되살아난 예전 '물어봤음' 기록이 없으므로 새 폰에서 시스템 창이 뜬다.
        assertEquals(DENIED, PermissionVerdict.status(rationale = false, deniedBefore = false))
    }

    @Test fun 화면이_없어_설명을_모르면_물어볼_수_있다고_본다() {
        assertEquals(DENIED, PermissionVerdict.status(rationale = null, deniedBefore = true))
    }
}
