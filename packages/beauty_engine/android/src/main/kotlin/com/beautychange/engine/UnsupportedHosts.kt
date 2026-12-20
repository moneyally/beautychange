package com.beautychange.engine

import com.beautychange.engine.gen.CameraConfigMsg
import com.beautychange.engine.gen.CameraHostApi
import com.beautychange.engine.gen.CameraSessionMsg
import com.beautychange.engine.gen.CaptureResultMsg
import com.beautychange.engine.gen.EngineEventMsg
import com.beautychange.engine.gen.ExportRequestMsg
import com.beautychange.engine.gen.ExportResultMsg
import com.beautychange.engine.gen.FilterBlendMsg
import com.beautychange.engine.gen.FlutterError
import com.beautychange.engine.gen.LensMsg
import com.beautychange.engine.gen.PreviewMsg
import com.beautychange.engine.gen.RenderHostApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow

/**
 * GPU 엔진(CameraX + GLES 3.2 + MediaPipe, 설계서 12·13장)이 들어오기 전의 자리.
 * 모든 호출이 같은 오류 코드를 돌려주므로 앱은 한 곳에서 안내 문구를 고른다.
 */
private fun unsupported(): Nothing =
    throw FlutterError("unsupported", "이 빌드에는 카메라·렌더 엔진이 아직 없습니다", null)

internal class UnsupportedCameraHost : CameraHostApi {
    override suspend fun open(config: CameraConfigMsg): CameraSessionMsg = unsupported()
    override suspend fun switchLens(lens: LensMsg): CameraSessionMsg = unsupported()
    override fun setFilter(blend: FilterBlendMsg) = unsupported()
    override fun setBeautyPlan(planJson: String) = unsupported()
    override fun setFaceEffect(effectId: String?, glitter: Long) = unsupported()
    override fun setZoom(ratio: Double) = unsupported()
    override fun setFocusPoint(x: Double, y: Double) = unsupported()
    override suspend fun capture(): CaptureResultMsg = unsupported()
    override suspend fun close() = Unit
    override fun events(): Flow<EngineEventMsg> = emptyFlow()
}

internal class UnsupportedRenderHost : RenderHostApi {
    override suspend fun openPreview(sourcePath: String, maxLongEdge: Long): PreviewMsg = unsupported()
    override suspend fun updatePreview(textureId: Long, planJson: String) = unsupported()
    override suspend fun closePreview(textureId: Long) = Unit
    override suspend fun export(request: ExportRequestMsg): ExportResultMsg = unsupported()
}
