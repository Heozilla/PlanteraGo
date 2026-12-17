import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../trips/models.dart';
import '../map/map_view.dart';
import 'place_search_sheet.dart';

/// A small map centred on [place] with its pin, so the user can see it is the right spot.
/// Tapping it (when [onChanged] is set) opens the full map, where the pin can be moved.
class PlacePreview extends ConsumerWidget {
  const PlacePreview({
    super.key,
    required this.place,
    this.provinceCode,
    this.onChanged,
    this.height = 170,
  });

  final Place place;
  final String? provinceCode;
  final ValueChanged<Place>? onChanged;
  final double height;

  Future<void> _open(BuildContext context) async {
    final position = LatLng(place.lat, place.lng);
    final picked = await Navigator.of(context).push<Place>(
      MaterialPageRoute(
        builder: (_) => PinPickerScreen(
          start: position,
          name: place.name,
          provinceCode: provinceCode,
          zoom: 15,
        ),
      ),
    );
    if (picked == null) return;
    final moved = picked.lat != place.lat || picked.lng != place.lng;
    if (!moved && picked.name == place.name) return;
    // Unmoved: keep the searched place (its id, address, type), only renamed; moved: a new pin.
    onChanged?.call(
      moved
          ? picked
          : Place(
              id: place.id,
              googlePlaceId: place.googlePlaceId,
              name: picked.name,
              address: place.address,
              lat: place.lat,
              lng: place.lng,
              primaryType: place.primaryType,
              rating: place.rating,
              ratingCount: place.ratingCount,
              photoName: place.photoName,
            ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = LatLng(place.lat, place.lng);
    final map = ref.watch(mapViewBuilderProvider)(
      MapViewData(
        markers: const [],
        route: const [],
        pins: [position],
        myLocationEnabled: false,
        focus: position,
        focusZoom: 15,
      ),
    );
    return ClipRRect(
      key: const Key('place.preview'),
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            // Looking only: dragging here would fight with the sheet's own scrolling.
            Positioned.fill(child: IgnorePointer(child: map)),
            if (onChanged != null)
              Positioned.fill(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(onTap: () => _open(context)),
                ),
              ),
            if (onChanged != null)
              Positioned(
                right: 8,
                bottom: 8,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.open_in_full, size: 14, color: AppColors.blue),
                        SizedBox(width: 6),
                        Text(
                          'Xem lớn / sửa vị trí',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
