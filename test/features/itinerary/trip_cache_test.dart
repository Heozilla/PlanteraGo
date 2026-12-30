import 'package:flutter_test/flutter_test.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const trip = CachedTrip(tripJson: {'name': 'Đà Lạt'}, itemsJson: [], serverTime: 't');
  var imageClears = 0;
  PrefsTripCache open() => PrefsTripCache(
    clearImages: () async {
      imageClears++;
    },
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({'theme': 'dark'});
    imageClears = 0;
  });

  test('upgrade removes legacy entries even outside the old index', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('trip_cache_index', ['t1']);
    await prefs.setString('trip_cache_t1', '{}');
    await prefs.setString('trip_cache_orphan', '{}');
    await open().setUser('a');
    expect(prefs.getKeys(), {'theme'});
    expect(imageClears, 1);
  });

  test('only the same account can restore offline data after restart', () async {
    final cache = open();
    await cache.setUser('a');
    await cache.write('t1', trip);
    final restored = open();
    await restored.setUser('a');
    expect((await restored.read('t1'))?.tripJson, trip.tripJson);
    expect(imageClears, 0);

    await restored.setUser('ab');
    expect(await restored.read('t1'), isNull);
    expect(imageClears, 1);
    await restored.write('t1', trip);
    await restored.setUser(null);
    await restored.write('late', trip);
    expect((await SharedPreferences.getInstance()).getKeys(), {'theme'});
    expect(imageClears, 2);
  });

  test('keep five recent trips and purge only revoked copies on refresh', () async {
    final cache = open();
    await cache.setUser('a');
    for (var i = 0; i < 6; i++) {
      await cache.write('t$i', trip);
    }
    expect(await cache.read('t0'), isNull);
    await cache.remove('t0');
    expect(imageClears, 1);
    expect(await cache.read('t1'), isNotNull);
    final access = cache.accessFor('t5');
    await cache.removeWhere((id) => id != 't5');
    expect(cache.accessFor('t5'), access);
    expect(imageClears, 2);
    await cache.removeWhere((id) => id != 't5');
    expect(imageClears, 2);
    final restored = open();
    await restored.setUser('a');
    expect(await restored.read('t1'), isNull);
    expect(await restored.read('t5'), isNotNull);
  });
}
