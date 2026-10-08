/// What this app is. The only file of `core/` that differs between the Farmer and the Delivery app.
abstract final class AppIdentity {
  /// The role the server must report for the signed-in user (RoleCodeFormat text).
  static const requiredRole = 'DELIVERY_STAFF';

  static const appName = 'AgriSage Giao hàng';

  static const wrongRoleMessage =
      'Tài khoản này không dùng được trên ứng dụng Giao hàng. Vui lòng đăng nhập bằng tài khoản tài xế.';
}
