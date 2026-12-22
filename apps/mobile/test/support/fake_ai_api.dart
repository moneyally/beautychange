import 'dart:typed_data';

import 'package:beautychange/features/ai/ai_api.dart';

/// 서버 없이 정해진 대답만 하는 AI.
class FakeAiApi implements AiApi {
  new({this.status = 'running', this.error, this.results = 0, this.balance = 10});

  String status;
  String? error;
  int results;
  int balance;
  int jobCalls = 0;
  final List<AiJobRequest> created = [];

  AiJob _job(String id) => AiJob(
    id: id,
    template: 'studio_profile',
    status: status,
    variants: 1,
    credits: 1,
    results: results,
    error: error,
    expired: false,
  );

  @override
  Future<void> ensureDevice({int? birthYear}) async {}

  @override
  Future<int> credits() async => balance;

  /// 서버가 정한 사용자 id. 결제 사용자 묶기 시험용.
  String user = 'u-1';

  @override
  Future<String> userId() async => user;

  @override
  Future<AiJob> create(AiJobRequest req) async {
    created.add(req);
    return _job('job-1');
  }

  @override
  Future<AiJob> job(String id) async {
    jobCalls++;
    return _job(id);
  }

  @override
  Future<Uint8List> result(String id, int n) async => Uint8List(0);

  /// 받은 신고 (작업, 장 번호, 이유, 메모).
  final List<(String, int, String, String?)> reports = [];

  /// 다음 신고를 이 오류로 실패시킨다.
  AiApiException? reportError;

  @override
  Future<void> report(String id, int n, {required String reason, String? note}) async {
    if (reportError case final e?) throw e;
    reports.add((id, n, reason, note));
  }

  /// 내 신고 내역 (서버가 돌려줄 목록). [myReportsError] 가 있으면 그 오류로 실패.
  List<AiReportEntry> mine = [];
  AiApiException? myReportsError;

  @override
  Future<List<AiReportEntry>> myReports() async {
    if (myReportsError case final e?) throw e;
    return mine;
  }
}
