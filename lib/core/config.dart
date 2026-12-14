import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Build-time settings, passed with `--dart-define`.
///
/// Release builds default to production (api.plantera.io.vn, plantera.io.vn), so a release built
/// without `--dart-define` still talks to the real backend. Debug builds default to a backend on
/// the development machine, reached from the Android emulator.
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: kReleaseMode ? 'https://api.plantera.io.vn/api/v1' : 'http://10.0.2.2:8000/api/v1',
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

/// Map style for MapLibre: VIETMAP raster tiles when a key is set, MapLibre's demo map otherwise.
///
/// VIETMAP's vector style serves tiles in its own encoding that stock MapLibre cannot read (only
/// the background colour shows), so the app draws VIETMAP's PNG tiles instead.
String get mapStyleUrl => vietmapTileKey.isEmpty
    ? 'https://demotiles.maplibre.org/style.json'
    : vietmapRasterStyle(vietmapTileKey);

/// Font for text drawn on the map (marker numbers): VIETMAP serves Roboto, the demo map Open Sans.
List<String> get mapLabelFont =>
    vietmapTileKey.isEmpty ? const ['Open Sans Semibold'] : const ['Roboto Medium'];

/// A MapLibre style (JSON) showing VIETMAP's raster map tiles.
String vietmapRasterStyle(String key) => jsonEncode({
  'version': 8,
  'glyphs': 'https://maps.vietmap.vn/maps/fonts/{fontstack}/{range}.pbf',
  'sources': {
    'vietmap': {
      'type': 'raster',
      'tiles': [
        'https://maps.vietmap.vn/maps/tiles/tm/{z}/{x}/{y}@2x.png'
            '?apikey=${Uri.encodeQueryComponent(key).replaceAll('+', '%20')}',
      ],
      'tileSize': 256,
      'maxzoom': 18,
      'attribution': '© VIETMAP',
    },
  },
  'layers': [
    {'id': 'vietmap', 'type': 'raster', 'source': 'vietmap'},
  ],
});
