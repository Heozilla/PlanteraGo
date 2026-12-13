import 'package:flutter/foundation.dart';

/// Build-time settings, passed with `--dart-define`.
///
/// Release builds default to production (api.plantera.io.vn, plantera.io.vn), so a release built
/// without `--dart-define` still talks to the real backend. Debug builds default to a backend on
/// the development machine, reached from the Android emulator.
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: kReleaseMode
      ? 'https://api.plantera.io.vn/api/v1'
      : 'http://10.0.2.2:8000/api/v1',
);

/// Web OAuth client ID: Google Sign-In uses it to issue an ID token the backend accepts.
/// It is public (it is also in the website's HTML). Empty disables Google sign-in.
const googleWebClientId = String.fromEnvironment(
  'GOOGLE_WEB_CLIENT_ID',
  defaultValue: kReleaseMode
      ? '740772978978-17e5bqtcmb7hkcje98idjllhiqv5ufih.apps.googleusercontent.com'
      : '',
);

/// Public website (privacy policy, account deletion page). No trailing slash.
const publicWebUrl = String.fromEnvironment(
  'PUBLIC_WEB_URL',
  defaultValue: 'https://plantera.io.vn',
);

/// VIETMAP tilemap key for the map style (a client-side key, separate from the backend's service
/// key). Without it the app falls back to MapLibre's demo map, fine for development only.
const vietmapTileKey = String.fromEnvironment('VIETMAP_TILE_KEY');

/// Map style URL for MapLibre.
String get mapStyleUrl => vietmapTileKey.isEmpty
    ? 'https://demotiles.maplibre.org/style.json'
    : 'https://maps.vietmap.vn/maps/styles/tm/style.json?apikey=$vietmapTileKey';
