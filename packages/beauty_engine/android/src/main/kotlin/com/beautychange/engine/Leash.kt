package com.beautychange.engine

import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.job

/**
 * 플러그인이 붙어 있는 동안만 도는 일. [cut] 하면 돌던 것이 모두 취소되고(finally 까지 돈다) 새로 시작하지도 않는다.
 *
 * 엔진이 없어지면 앱(Dart)의 답이 영영 오지 않아서, 답을 기다리던 일이 해독기를 쥔 채 남는다.
 */
internal class Leash {
    private val alive = Job()

    suspend fun <T> hold(block: suspend () -> T): T = coroutineScope {
        val work = coroutineContext.job
        val tie = alive.invokeOnCompletion { work.cancel() }
        try {
            block()
        } finally {
            tie.dispose()
        }
    }

    fun cut() = alive.cancel()
}
