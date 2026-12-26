package com.beautychange.engine

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LeashTest {
    @Test fun 답을_기다리던_일은_끊기면서_정리까지_한다() = runBlocking {
        val leash = Leash()
        var released = false
        val work = async(start = CoroutineStart.UNDISPATCHED) {
            runCatching {
                leash.hold {
                    try {
                        awaitCancellation()
                    } finally {
                        released = true
                    }
                }
            }
        }
        leash.cut()
        val end = withTimeout(2000) { work.await() }
        assertTrue(end.exceptionOrNull() is CancellationException)
        assertTrue(released)
    }

    @Test fun 그냥_끝난_일은_결과를_그대로_주고_떨어진_뒤에는_시작하지_않는다() = runBlocking {
        val leash = Leash()
        assertEquals(3, leash.hold { 3 })
        leash.cut()
        val gate = CompletableDeferred<Unit>()
        assertTrue(runCatching { withTimeout(2000) { leash.hold { gate.await() } } }.exceptionOrNull() is CancellationException)
    }
}
