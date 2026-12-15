import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/network/dio_provider.dart';
import '../core/session/session_manager.dart';
import '../features/account/screens/account_screen.dart';
import '../features/account/screens/change_password_screen.dart';
import '../features/auth/screens/login_screen.dart';
import '../features/auth/screens/splash_screen.dart';
import '../features/deliveries/data/delivery_attempt_logic.dart';
import '../features/deliveries/screens/attempt_complete_screen.dart';
import '../features/deliveries/screens/delivery_detail_screen.dart';
import '../features/deliveries/screens/incident_report_screen.dart';
import '../features/deliveries/screens/delivery_list_screen.dart';
import '../features/overview/screens/overview_screen.dart';
import '../features/return_pickups/screens/return_pickup_screen.dart';
import '../shared/widgets/app_shell.dart';

abstract class AppRoutes {
  static const splash = '/';
  static const login = '/login';

  // Shell tabs
  static const overview = '/overview';
  static const deliveries = '/deliveries';
  static const account = '/account';

  // Full-screen pages (no tab bar)
  static const deliveryDetail = '/deliveries/:id';
  static const changePassword = '/account/password';
  static const deliveryComplete = '/deliveries/:id/complete';
  static const deliveryIncident = '/deliveries/:id/incident';
  // Returned goods the store asked this driver to collect (FLOW_4 §6a).
  static const returnPickup = '/return-pickups/:id';

  static String deliveryDetailPath(String id) => '/deliveries/$id';
  static String deliveryCompletePath(String id, AttemptOutcome outcome) => '/deliveries/$id/complete?outcome=${outcome.name}';
  static String deliveryIncidentPath(String id) => '/deliveries/$id/incident';
  static String returnPickupPath(String id) => '/return-pickups/$id';
}

/// Screens a signed-out driver may open; a signed-in driver who lands on one of them is sent on to the app.
const _guestRoutes = {AppRoutes.splash, AppRoutes.login};

/// Where the router sends the driver, or null to let the navigation go ahead. Pure so it can be unit tested.
String? resolveRedirect({
  required SessionStatus status,
  required String location,
  required String? from,
}) {
  if (status == SessionStatus.restoring) {
    // Hold every location on the splash until the stored token has been checked with the server.
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }

  if (status == SessionStatus.signedOut) {
    if (location == AppRoutes.splash) return AppRoutes.login;
    if (_guestRoutes.contains(location)) return null;
    return '${AppRoutes.login}?from=${Uri.encodeComponent(location)}';
  }

  // Signed in.
  if (_guestRoutes.contains(location)) {
    return _safeReturnPath(from) ?? AppRoutes.overview;
  }
  return null;
}

/// Only an in-app path may be returned to; never an external URL or a guest-only screen.
String? _safeReturnPath(String? from) {
  if (from == null || !from.startsWith('/') || from.startsWith('//')) return null;
  final path = Uri.tryParse(from)?.path;
  if (path == null || _guestRoutes.contains(path)) return null;
  return from;
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final session = ref.watch(sessionManagerProvider);

  return GoRouter(
    initialLocation: AppRoutes.splash,
    debugLogDiagnostics: true,
    refreshListenable: session,
    redirect: (context, state) => resolveRedirect(
      status: session.status,
      location: state.uri.path,
      from: state.uri.queryParameters['from'],
    ),
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, __) => const SplashScreen()),
      GoRoute(path: AppRoutes.login, builder: (_, __) => const LoginScreen()),
      GoRoute(path: AppRoutes.changePassword, builder: (_, __) => const ChangePasswordScreen()),
      GoRoute(
        path: AppRoutes.returnPickup,
        builder: (_, state) => ReturnPickupScreen(pickupId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.deliveryDetail,
        builder: (_, state) => DeliveryDetailScreen(deliveryId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.deliveryComplete,
        builder: (_, state) => AttemptCompleteScreen(
          deliveryId: state.pathParameters['id']!,
          outcome: AttemptOutcome.fromName(state.uri.queryParameters['outcome']) ?? AttemptOutcome.full,
        ),
      ),
      GoRoute(
        path: AppRoutes.deliveryIncident,
        builder: (_, state) => IncidentReportScreen(deliveryId: state.pathParameters['id']!),
      ),
      ShellRoute(
        builder: (_, __, child) => AppShell(child: child),
        routes: [
          GoRoute(path: AppRoutes.overview, builder: (_, __) => const OverviewScreen()),
          GoRoute(
            path: AppRoutes.deliveries,
            builder: (_, state) => DeliveryListScreen(initialTab: DeliveryTab.fromName(state.uri.queryParameters['tab'])),
          ),
          GoRoute(path: AppRoutes.account, builder: (_, __) => const AccountScreen()),
        ],
      ),
    ],
  );
});
