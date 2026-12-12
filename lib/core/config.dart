/// Build-time settings, passed with `--dart-define`.
///
/// `flutter run --dart-define=API_BASE_URL=https://api.example.com/api/v1`
/// The default reaches a backend on the development machine from the Android emulator.
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000/api/v1',
);

/// Web OAuth client ID: Google Sign-In uses it to issue an ID token the backend accepts.
/// Empty means Google sign-in is not configured in this build.
const googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

/// Public website (privacy policy, account deletion page). No trailing slash.
const publicWebUrl = String.fromEnvironment(
  'PUBLIC_WEB_URL',
  defaultValue: 'https://planterago.vn',
);
