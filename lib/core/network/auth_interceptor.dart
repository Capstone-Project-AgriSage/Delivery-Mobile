// core copied from Farmer-Mobile@3eb1305
import 'package:dio/dio.dart';

import '../session/session_manager.dart';
import '../utils/json_utils.dart';
import 'app_exception.dart';

/// Puts the Bearer token on every call, renews it when it runs out, and turns every failure into an [AppException].
///
/// - A token that is (almost) expired is renewed before the call. The session only ends when the server refuses to
///   renew it; without a network the call fails and the driver stays signed in.
/// - A 401 renews the token once and repeats the call, except on the sign-in/sign-up/change-password calls, where a
///   401 only means "wrong credentials" (a wrong current password must not sign the user out).
/// - A 403 only reports an error; a 429 reports "too many attempts".
class AuthInterceptor extends Interceptor {
  AuthInterceptor({required SessionManager session, required Dio dio, required Dio refreshDio})
      : _session = session,
        _dio = dio,
        _refreshDio = refreshDio;

  final SessionManager _session;

  /// Repeats a call after a renewal.
  final Dio _dio;

  /// Has no interceptors, so a renewal never waits for itself.
  final Dio _refreshDio;

  Future<bool>? _renewal;

  static const _retriedKey = 'auth_retried';

  /// Calls that carry no token, and calls whose 401 is a normal business answer.
  static const _anonymousPaths = {'/api/auth/login', '/api/auth/register'};
  static const _keepSessionOn401 = {'/api/auth/login', '/api/auth/register', '/api/auth/change-password'};

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (_anonymousPaths.contains(options.path)) return handler.next(options);
    if (_session.token == null) return handler.next(options);

    if (_session.isExpired) {
      AppException? problem;
      try {
        if (!await _renewOnce()) problem = const AppException.sessionExpired();
      } on DioException catch (error) {
        problem = AppException.fromDio(error);
      }
      if (problem != null) {
        return handler.reject(
          DioException(requestOptions: options, type: DioExceptionType.cancel, error: problem),
          true,
        );
      }
    }

    options.headers['Authorization'] = 'Bearer ${_session.token}';
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    if (err.error is AppException) return handler.next(err);

    final request = err.requestOptions;
    if (err.response?.statusCode != 401 || _keepSessionOn401.contains(request.path)) {
      return handler.next(err.copyWith(error: AppException.fromDio(err)));
    }

    if (request.extra[_retriedKey] != true && _session.token != null) {
      try {
        // Another call may have renewed the token while this one was on its way.
        final renewed = request.headers['Authorization'] != 'Bearer ${_session.token}' || await _renewOnce();
        if (renewed) return handler.resolve(await _repeat(request));
      } on DioException catch (error) {
        return handler.next(error.error is AppException ? error : error.copyWith(error: AppException.fromDio(error)));
      }
    }

    await _session.expire();
    handler.next(err.copyWith(error: const AppException.sessionExpired()));
  }

  Future<Response<dynamic>> _repeat(RequestOptions request) {
    request.extra[_retriedKey] = true;
    // A form can be sent only once.
    final data = request.data;
    if (data is FormData) request.data = data.clone();
    return _dio.fetch<dynamic>(request);
  }

  /// The refresh token works once, and using it twice makes the server close the session, so calls that need a
  /// renewal at the same time share one.
  Future<bool> _renewOnce() => _renewal ??= _renew().whenComplete(() => _renewal = null);

  /// False when the session is over; throws when the server could not be asked.
  Future<bool> _renew() async {
    final used = _session.refreshToken;
    if (used == null) {
      await _session.expire();
      return false;
    }

    Map<String, dynamic>? data;
    try {
      data = (await _refreshDio.post<Map<String, dynamic>>('/api/auth/refresh', data: {'refreshToken': used})).data;
    } on DioException catch (error) {
      if (!const {400, 401, 403}.contains(error.response?.statusCode)) rethrow;
    }

    // The driver signed out (or someone else signed in) while the server was answering: leave that session alone.
    if (_session.refreshToken != used) return false;

    final accessToken = asStringOrNull(data?['accessToken']);
    final refreshToken = asStringOrNull(data?['refreshToken']);
    final expiresAt = asDateTime(data?['expiresAt']);
    if (accessToken == null || refreshToken == null || expiresAt == null) {
      await _session.expire();
      return false;
    }
    await _session.renew(accessToken: accessToken, expiresAt: expiresAt, refreshToken: refreshToken);
    return true;
  }
}
