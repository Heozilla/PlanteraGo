import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:planterago/core/config.dart';

void main() {
  test('vietmap_style_uses_raster_png_tiles_with_the_key', () {
    final style = jsonDecode(vietmapRasterStyle('KEY123')) as Map<String, dynamic>;

    final source = (style['sources'] as Map<String, dynamic>)['vietmap'] as Map<String, dynamic>;
    expect(source['type'], 'raster');
    final tiles = (source['tiles'] as List).cast<String>();
    expect(tiles.single, startsWith('https://maps.vietmap.vn/maps/tiles/tm/{z}/{x}/{y}@2x.png'));
    expect(tiles.single, endsWith('apikey=KEY123'));
    // Numbered markers need glyphs: VIETMAP serves Roboto, not MapLibre's default Open Sans.
    expect(style['glyphs'], 'https://maps.vietmap.vn/maps/fonts/{fontstack}/{range}.pbf');
    expect((style['layers'] as List).single['type'], 'raster');
  });

  test('key_is_url_encoded', () {
    expect(vietmapRasterStyle('a b&c'), contains('apikey=a%20b%26c'));
  });
}
