import 'package:app_usage/app_usage.dart';
import 'package:dio/dio.dart';

/// [UsageActionTracker] that also reads LubeLogger's answer to a write.
///
/// The server refuses a write with a 200 and `{"success": false}` rather than an
/// error status, so the status alone would count a refusal as an accepted
/// action. The repository judges the same body the same way (`_ensureSuccess`).
class LubeLoggerUsageActionTracker extends UsageActionTracker {
  LubeLoggerUsageActionTracker(
    super.reporter, {
    super.ignore,
    super.valueAfter,
  });

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    final body = response.data;
    if (body is Map && body['success'] == false) {
      return handler.next(response);
    }
    super.onResponse(response, handler);
  }
}
