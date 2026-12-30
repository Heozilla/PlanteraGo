import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../map/map_view.dart';
import '../provinces/geo.dart';
import '../trips/models.dart';
import 'places_repository.dart';

/// "1,2 km" / "850 m".
String formatKm(double km) =>
    km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(1).replaceAll('.', ',')} km';

/// Search places (VIETMAP through the backend) and return the chosen place, or a pin dropped
/// by hand on the map. [near] or [provinceCode] biases results; [initialCategory] runs a category
/// search first.
Future<Place?> showPlaceSearchSheet(
  BuildContext context, {
  Place? current,
  LatLng? near,
  String? provinceCode,
  PlaceCategory? initialCategory,
}) {
  if (current != null && current.googlePlaceId == null && initialCategory == null) {
    return pickMapPin(context, current: current, provinceCode: provinceCode);
  }
  return showModalBottomSheet<Place>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => PlaceSearchSheet(
      current: current,
      near: near,
      provinceCode: provinceCode,
      initialCategory: initialCategory,
    ),
  );
}

class PlaceSearchSheet extends ConsumerStatefulWidget {
  const PlaceSearchSheet({
    super.key,
    this.current,
    this.near,
    this.provinceCode,
    this.initialCategory,
  });

  final Place? current;
  final LatLng? near;
  final String? provinceCode;
  final PlaceCategory? initialCategory;

  @override
  ConsumerState<PlaceSearchSheet> createState() => _PlaceSearchSheetState();
}

class _PlaceSearchSheetState extends ConsumerState<PlaceSearchSheet> {
  static const debounce = Duration(milliseconds: 300);

  final _query = TextEditingController();
  Timer? _debounce;
  String _sessionToken = newSessionToken();
  PlaceCategory? _category;
  List<PlaceSuggestion> _suggestions = const [];
  List<PlaceSuggestion> _results = const [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final category = widget.initialCategory;
    if (category != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _searchCategory(category));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  PlacesRepository get _repo => ref.read(placesRepositoryProvider);

  LatLng? get _bias {
    final current = widget.current;
    if (current != null) return LatLng(current.lat, current.lng);
    return widget.near ??
        ref.read(provinceShapesProvider).value?.boundaryOf(widget.provinceCode)?.center;
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _category = null;
    final query = text.trim();
    if (query.length < 2) {
      setState(() {
        _suggestions = const [];
        _results = const [];
      });
      return;
    }
    _debounce = Timer(debounce, () => _autocomplete(query));
  }

  Future<void> _autocomplete(String query) => _guard(() async {
    final bias = _bias;
    final suggestions = await _repo.autocomplete(
      query,
      lat: bias?.latitude,
      lng: bias?.longitude,
      sessionToken: _sessionToken,
    );
    if (mounted) {
      setState(() {
        _suggestions = suggestions;
        _results = const [];
      });
    }
  });

  Future<void> _searchCategory(PlaceCategory category) => _guard(() async {
    setState(() => _category = category);
    final text = _query.text.trim();
    final bias = _bias;
    final results = await _repo.search(
      text.isEmpty ? category.query : text,
      type: category.type,
      lat: bias?.latitude,
      lng: bias?.longitude,
    );
    if (mounted) {
      setState(() {
        _results = results;
        _suggestions = const [];
      });
    }
  });

  Future<void> _pickSuggestion(PlaceSuggestion suggestion) => _guard(() async {
    final navigator = Navigator.of(context);
    final place = await _repo.details(suggestion.googlePlaceId, sessionToken: _sessionToken);
    _sessionToken = newSessionToken(); // the session ends with a details call
    navigator.pop(place);
  });

  Future<void> _pinOnMap() async {
    final navigator = Navigator.of(context);
    final place = await pickMapPin(
      context,
      current: widget.current,
      near: widget.near,
      provinceCode: widget.provinceCode,
    );
    if (place != null && mounted) navigator.pop(place);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.provinceCode != null) ref.watch(provinceShapesProvider);
    final theme = Theme.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('place.query'),
                controller: _query,
                autofocus: widget.initialCategory == null,
                decoration: InputDecoration(
                  hintText: 'Tìm địa điểm, quán ăn…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _busy
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(14)),
                  ),
                ),
                onChanged: _onChanged,
              ),
            ),
            SizedBox(
              height: 52,
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                children: [
                  for (final category in PlaceCategory.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: Key('place.category.${category.name}'),
                        label: Text(category.label),
                        selected: _category == category,
                        onSelected: (_) => _searchCategory(category),
                      ),
                    ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ),
            Expanded(
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  for (final s in _suggestions)
                    ListTile(
                      leading: const Icon(Icons.place_outlined),
                      title: Text(s.mainText),
                      subtitle: s.secondaryText == null ? null : Text(s.secondaryText!),
                      onTap: _busy ? null : () => _pickSuggestion(s),
                    ),
                  for (final p in _results)
                    ListTile(
                      leading: const Icon(Icons.place),
                      title: Text(p.mainText),
                      subtitle: Text(
                        [
                          if (p.rating != null)
                            '★ ${p.rating!.toStringAsFixed(1)} (${p.ratingCount ?? 0})',
                          if (p.distanceKm != null) formatKm(p.distanceKm!),
                          ?p.secondaryText,
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: _busy ? null : () => _pickSuggestion(p),
                    ),
                  ListTile(
                    key: const Key('place.pin'),
                    leading: const Icon(Icons.push_pin_outlined),
                    title: const Text('Ghim trên bản đồ'),
                    subtitle: Text(widget.current?.name ?? 'Chọn vị trí bằng tay'),
                    onTap: _pinOnMap,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Both the search sheet and the preview reopen the same saved point.
Future<Place?> pickMapPin(
  BuildContext context, {
  Place? current,
  LatLng? near,
  String? provinceCode,
}) async {
  final start = current == null ? near : LatLng(current.lat, current.lng);
  final picked = await Navigator.of(context).push<Place>(
    MaterialPageRoute(
      builder: (_) => PinPickerScreen(
        start: start,
        name: current?.name,
        provinceCode: provinceCode,
        zoom: current == null ? 14 : 15,
      ),
    ),
  );
  // MapLibre normalizes longitude, so compare against the actual initial camera point.
  if (picked == null ||
      picked.googlePlaceId != null ||
      current == null ||
      picked.lat != start!.latitude ||
      picked.lng != start.longitude) {
    return picked;
  }
  if (picked.name == current.name) return current;
  // Provider IDs are shared across trips. A custom name belongs to a private pin.
  return Place(
    name: picked.name,
    address: current.address,
    lat: current.lat,
    lng: current.lng,
    primaryType: current.primaryType,
  );
}

/// Full-screen map: long-press to drop a pin, name it, confirm.
class PinPickerScreen extends ConsumerStatefulWidget {
  const PinPickerScreen({super.key, this.start, this.name, this.provinceCode, this.zoom = 14});

  final LatLng? start;

  /// The place's name when checking a chosen place (kept unless the user changes it).
  final String? name;
  final String? provinceCode;
  final double zoom;

  @override
  ConsumerState<PinPickerScreen> createState() => _PinPickerScreenState();
}

class _PinPickerScreenState extends ConsumerState<PinPickerScreen> {
  late LatLng? _pin = widget.start;
  late final _name = TextEditingController(text: widget.name ?? 'Điểm đã ghim');

  @override
  void initState() {
    super.initState();
    // "Dùng vị trí này" turns off while the name is empty.
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final buildMap = ref.watch(mapViewBuilderProvider);
    final province = widget.provinceCode == null
        ? null
        : ref.watch(provinceShapesProvider).value?.boundaryOf(widget.provinceCode);
    final pin = _pin;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ghim trên bản đồ'),
        actions: [
          if (widget.name != null)
            IconButton(
              tooltip: 'Tìm địa điểm khác',
              icon: const Icon(Icons.search),
              onPressed: () async {
                final place = await showPlaceSearchSheet(
                  context,
                  near: pin,
                  provinceCode: widget.provinceCode,
                );
                if (place != null && context.mounted) Navigator.pop(context, place);
              },
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: buildMap(
              MapViewData(
                markers: const [],
                route: const [],
                pins: pin == null ? const [] : [pin],
                boundary: province?.rings ?? const [],
                fallbackBounds: province?.bounds,
                myLocationEnabled: false,
                focus: pin,
                focusZoom: widget.zoom,
                onLongPress: (position) => setState(() => _pin = position),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  pin == null
                      ? 'Nhấn giữ trên bản đồ để đặt ghim'
                      : 'Chấm đỏ là vị trí đã chọn. Sai chỗ? Nhấn giữ vào đúng chỗ để dời ghim.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Tên địa điểm'),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: pin == null || _name.text.trim().isEmpty
                        ? null
                        : () => Navigator.pop(
                            context,
                            Place(name: _name.text.trim(), lat: pin.latitude, lng: pin.longitude),
                          ),
                    child: const Text('Dùng vị trí này'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
