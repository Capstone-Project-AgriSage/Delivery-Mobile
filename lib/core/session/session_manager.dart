// core copied from Farmer-Mobile@3eb1305
import 'package:flutter/foundation.dart';

import '../storage/token_store.dart';
import '../utils/json_utils.dart';

enum SessionStatus {
  /// The app has just started and has not yet decided whether the stored token is still good.
  restoring,
  signedOut,
  signedIn,
}

class SessionUser {
  const SessionUser({
    required this.id,
    required this.fullName,
    required this.role,
    this.phoneNumber,
    this.email,
  });

  final String id;
  final String fullName;
  final String role;
  final String? phoneNumber;
  final String? email;

  factory SessionUser.fromJson(Map<String, dynamic> json) => SessionUser(
        id: asString(json['id']),
        fullName: asString(json['fullName']),
        role: asString(json['role']),
        phoneNumber: asStringOrNull(json['phoneNumber']),
        email: asStringOrNull(json['email']),
      );
}

/// The signed-in state of the app. It is the router's `refreshListenable`, so a sign-out or an expiry anywhere (for
/// example in the HTTP interceptor) sends the user back to the login screen.
class SessionManager extends ChangeNotifier {
  SessionManager({required TokenStore store, DateTime Function()? clock})
      : _store = store,
        _clock = clock ?? DateTime.now;

  /// A token is treated as expired this long before its real expiry, so a request is never sent with a token that
  /// dies on the way.
  static const expirySkew = Duration(seconds: 30);

  final TokenStore _store;
  final DateTime Function() _clock;

  final ValueNotifier<int> _profileChanges = ValueNotifier(0);

  SessionStatus _status = SessionStatus.restoring;
  String? _token;
  String? _refreshToken;
  DateTime? _expiresAt;
  SessionUser? _user;
  String? _message;

  SessionStatus get status => _status;
  bool get isSignedIn => _status == SessionStatus.signedIn;
  String? get token => _token;

  /// Renews an expired [token]; it changes on every renewal. Null when the session cannot be renewed.
  String? get refreshToken => _refreshToken;
  DateTime? get expiresAt => _expiresAt;
  SessionUser? get user => _user;

  /// Why the user was signed out (shown once on the login screen), or null.
  String? get message => _message;

  /// Fires when the signed-in user's own details change (a new name). Kept apart from this manager's own listeners on
  /// purpose: those drive the router, and a router refresh while a page is pushed on top of the tab shell leaves that
  /// page stuck on screen, so a saved profile could not close its own form.
  ValueListenable<int> get profileChanges => _profileChanges;

  bool get isExpired {
    final expiresAt = _expiresAt;
    if (expiresAt == null) return false;
    return !_clock().toUtc().isBefore(expiresAt.subtract(expirySkew));
  }

  /// Reads the stored token. A usable one, or an expired one that can still be renewed, is held while the app asks
  /// the server who it belongs to ([completeRestore]); anything else leaves the user signed out.
  Future<void> restore() async {
    final stored = await _store.read();
    if (stored == null) {
      _setSignedOut();
      return;
    }
    _token = stored.accessToken;
    _refreshToken = stored.refreshToken;
    _expiresAt = stored.expiresAt;
    if (isExpired && _refreshToken == null) {
      await _store.clear();
      _clearMemory();
      _setSignedOut(message: 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.');
      return;
    }
    // Stays `restoring`: the router keeps the splash on screen until the server has confirmed the token.
  }

  bool get hasStoredToken => _status == SessionStatus.restoring && _token != null;

  void completeRestore(SessionUser user) {
    _user = user;
    _message = null;
    _status = SessionStatus.signedIn;
    notifyListeners();
  }

  Future<void> signIn({
    required String accessToken,
    required DateTime expiresAt,
    required SessionUser user,
    String? refreshToken,
  }) async {
    _token = accessToken;
    _refreshToken = refreshToken;
    _expiresAt = expiresAt.toUtc();
    _user = user;
    _message = null;
    await _write();
    _status = SessionStatus.signedIn;
    notifyListeners();
  }

  /// Swaps in the tokens of a renewed session. Does not notify the router: the same user is still signed in.
  Future<void> renew({required String accessToken, required DateTime expiresAt, required String refreshToken}) async {
    _token = accessToken;
    _refreshToken = refreshToken;
    _expiresAt = expiresAt.toUtc();
    await _write();
  }

  Future<void> _write() =>
      _store.write(StoredSession(accessToken: _token!, expiresAt: _expiresAt!, refreshToken: _refreshToken));

  /// Replaces the details of the signed-in user. Does not notify the router: nothing about routing changes.
  void updateUser(SessionUser user) {
    _user = user;
    _profileChanges.value++;
  }

  /// The token is no longer good (expired, or the server answered 401). Safe to call from several requests at once.
  Future<void> expire({String? message}) async {
    if (_status == SessionStatus.signedOut && _token == null) return;
    await _store.clear();
    _clearMemory();
    _setSignedOut(message: message ?? 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.');
  }

  /// The user chose to sign out.
  Future<void> signOut() async {
    await _store.clear();
    _clearMemory();
    _setSignedOut();
  }

  /// Drops a stored token the server did not accept for a reason other than expiry (for example a wrong role).
  Future<void> rejectRestored({String? message}) async {
    await _store.clear();
    _clearMemory();
    _setSignedOut(message: message);
  }

  void _clearMemory() {
    _token = null;
    _refreshToken = null;
    _expiresAt = null;
    _user = null;
  }

  void _setSignedOut({String? message}) {
    _message = message;
    _status = SessionStatus.signedOut;
    notifyListeners();
  }

  @override
  void dispose() {
    _profileChanges.dispose();
    super.dispose();
  }
}
