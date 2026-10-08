// core adapted from Farmer-Mobile@3eb1305 (the payOS settings are dropped: this app does not take payments)
/// Build-time settings, injected with `--dart-define-from-file=env/<name>.json`.
abstract final class Env {
  static const apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:5206',
  );

  static const showDevTools = bool.fromEnvironment('SHOW_DEV_TOOLS');
}
