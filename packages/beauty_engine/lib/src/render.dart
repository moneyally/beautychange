import 'dart:convert';

import 'package:beauty_engine/src/engine_error.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';

enum ImageFormat { jpeg, heic, png }

@immutable
class RenderPreview {
  const new({required this.textureId, required this.width, required this.height});

  final int textureId;
  final int width;
  final int height;
}

@immutable
class ExportRequest {
  const new({
    required this.sourcePath,
    required this.plan,
    required this.outPath,
    this.maxLongEdge = 0,
    this.watermark = false,
    this.format = ImageFormat.jpeg,
    this.quality = 92,
    this.keepLocation = false,
    this.retouchedLabel = false,
  });

  final String sourcePath;
  final RenderPlan plan;
  final String outPath;

  /// 0 이면 원본 크기. 무료 사용자는 PaywallGate.export 가 정한 값.
  final int maxLongEdge;
  final bool watermark;
  final ImageFormat format;
  final int quality;

  /// false 면 원본 GPS 메타데이터를 옮기지 않는다.
  final bool keepLocation;

  /// true 면 결과 메타데이터에 '보정한 사진' 표기를 넣는다.
  final bool retouchedLabel;
}

@immutable
class ExportResult {
  const new({
    required this.path,
    required this.width,
    required this.height,
    required this.renderHash,
  });

  final String path;
  final int width;
  final int height;
  final String renderHash;
}

abstract interface class RenderEngine {
  Future<RenderPreview> openPreview(String sourcePath, {int maxLongEdge = 2048});
  Future<void> updatePreview(int textureId, RenderPlan plan);
  Future<void> closePreview(int textureId);
  Future<ExportResult> export(ExportRequest request);
}

class PigeonRenderEngine implements RenderEngine {
  new([RenderHostApi? api]) : _api = api ?? RenderHostApi();

  final RenderHostApi _api;

  @override
  Future<RenderPreview> openPreview(String sourcePath, {int maxLongEdge = 2048}) =>
      guardEngine(() async {
        final p = await _api.openPreview(sourcePath, maxLongEdge);
        return RenderPreview(textureId: p.textureId, width: p.width, height: p.height);
      });

  @override
  Future<void> updatePreview(int textureId, RenderPlan plan) =>
      guardEngine(() => _api.updatePreview(textureId, jsonEncode(plan.toEngineJson())));

  @override
  Future<void> closePreview(int textureId) => guardEngine(() => _api.closePreview(textureId));

  @override
  Future<ExportResult> export(ExportRequest request) => guardEngine(() async {
    final r = await _api.export(
      ExportRequestMsg(
        sourcePath: request.sourcePath,
        planJson: jsonEncode(request.plan.toEngineJson()),
        maxLongEdge: request.maxLongEdge,
        watermark: request.watermark,
        format: ImageFormatMsg.values.byName(request.format.name),
        quality: request.quality,
        outPath: request.outPath,
        keepLocation: request.keepLocation,
        retouchedLabel: request.retouchedLabel,
      ),
    );
    if (r.renderHash != request.plan.hash) {
      // 엔진이 다른 계획을 그렸다. 저장본이 화면과 다를 수 있으므로 실패로 본다.
      throw const EngineException(EngineErrorCode.unknown, 'render hash mismatch');
    }
    return ExportResult(path: r.path, width: r.width, height: r.height, renderHash: r.renderHash);
  });
}
