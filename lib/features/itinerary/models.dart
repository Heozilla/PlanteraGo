import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../trips/models.dart';

enum ItemKind {
  sightseeing('Tham quan', Icons.photo_camera_outlined, Color(0xFF0066FA)),
  food('Ăn uống', Icons.restaurant, Color(0xFFE8710A)),
  transport('Di chuyển', Icons.directions_bus_outlined, Color(0xFF12A150)),
  stay('Lưu trú', Icons.hotel_outlined, Color(0xFF8E44AD)),
  other('Khác', Icons.more_horiz, Color(0xFF6B7280));

  const ItemKind(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;

  static ItemKind parse(String value) =>
      ItemKind.values.firstWhere((k) => k.name == value, orElse: () => ItemKind.other);
}

/// A time of day as minutes after midnight; the API uses "HH:MM".
class ClockTime implements Comparable<ClockTime> {
  const ClockTime(this.minutes);

  ClockTime.hm(int hour, int minute) : minutes = hour * 60 + minute;

  factory ClockTime.parse(String value) {
    final parts = value.split(':');
    return ClockTime.hm(int.parse(parts[0]), int.parse(parts[1]));
  }

  final int minutes;

  int get hour => minutes ~/ 60;
  int get minute => minutes % 60;

  @override
  String toString() => '${two(hour)}:${two(minute)}';

  @override
  int compareTo(ClockTime other) => minutes.compareTo(other.minutes);

  @override
  bool operator ==(Object other) => other is ClockTime && other.minutes == minutes;

  @override
  int get hashCode => minutes;
}

class Item {
  const Item({
    required this.id,
    required this.day,
    required this.startTime,
    required this.endTime,
    required this.kind,
    required this.title,
    required this.place,
    required this.note,
    required this.estCostVnd,
    required this.createdByName,
    required this.version,
    required this.json,
  });

  final String id;
  final DateTime day;
  final ClockTime startTime;
  final ClockTime? endTime;
  final ItemKind kind;
  final String title;
  final Place? place;
  final String? note;
  final int? estCostVnd;
  final String createdByName;
  final int version;

  /// The API body, kept for the offline cache.
  final Map<String, dynamic> json;

  factory Item.fromJson(Map<String, dynamic> json) => Item(
    id: json['id'] as String,
    day: parseApiDate(json['day'] as String),
    startTime: ClockTime.parse(json['start_time'] as String),
    endTime: json['end_time'] == null ? null : ClockTime.parse(json['end_time'] as String),
    kind: ItemKind.parse(json['kind'] as String),
    title: json['title'] as String,
    place: json['place'] == null ? null : Place.fromJson(json['place'] as Map<String, dynamic>),
    note: json['note'] as String?,
    estCostVnd: json['est_cost_vnd'] as int?,
    createdByName: json['created_by_name'] as String,
    version: json['version'] as int,
    json: json,
  );

  /// Whether this item's time range touches [other]'s (same day). Items without an end time
  /// count as a single minute.
  bool overlaps(Item other) {
    if (other.id == id || other.day != day) return false;
    final aEnd = (endTime ?? startTime).minutes.clamp(startTime.minutes + 1, 24 * 60);
    final bEnd = (other.endTime ?? other.startTime).minutes.clamp(
      other.startTime.minutes + 1,
      24 * 60,
    );
    return startTime.minutes < bEnd && other.startTime.minutes < aEnd;
  }
}

/// Sorts by start time, then end time, then title, so every device shows the same order.
int compareItems(Item a, Item b) {
  final byStart = a.startTime.compareTo(b.startTime);
  if (byStart != 0) return byStart;
  final byEnd = (a.endTime ?? a.startTime).compareTo(b.endTime ?? b.startTime);
  return byEnd != 0 ? byEnd : a.title.compareTo(b.title);
}

/// Fields of the item form. [toCreate] builds the POST body; [changesFrom] the PATCH fields.
class ItemDraft {
  const ItemDraft({
    required this.day,
    required this.startTime,
    this.endTime,
    required this.kind,
    required this.title,
    this.place,
    this.note,
    this.estCostVnd,
  });

  final DateTime day;
  final ClockTime startTime;
  final ClockTime? endTime;
  final ItemKind kind;
  final String title;
  final Place? place;
  final String? note;
  final int? estCostVnd;

  Map<String, dynamic> toCreate() => {
    'day': apiDate(day),
    'start_time': '$startTime',
    'end_time': endTime?.toString(),
    'kind': kind.name,
    'title': title,
    'place': place?.toInput(),
    'note': note,
    'est_cost_vnd': estCostVnd,
  };

  Map<String, dynamic> changesFrom(Item item) => {
    if (day != item.day) 'day': apiDate(day),
    if (startTime != item.startTime) 'start_time': '$startTime',
    if (endTime != item.endTime) 'end_time': endTime?.toString(),
    if (kind != item.kind) 'kind': kind.name,
    if (title != item.title) 'title': title,
    if (place?.googlePlaceId != item.place?.googlePlaceId ||
        place?.lat != item.place?.lat ||
        place?.name != item.place?.name ||
        place?.lng != item.place?.lng)
      'place': place?.toInput(),
    if (note != item.note) 'note': note,
    if (estCostVnd != item.estCostVnd) 'est_cost_vnd': estCostVnd,
  };
}

/// `GET /trips/{id}/changes` answer.
class ChangesPayload {
  const ChangesPayload({
    required this.serverTime,
    required this.tripJson,
    required this.items,
    required this.deletedItemIds,
    required this.membersChanged,
    this.expensesChanged = false,
    this.packingChanged = false,
    this.journalChanged = false,
  });

  /// Sent back unchanged as the next `since`.
  final String serverTime;
  final Map<String, dynamic>? tripJson;
  final List<Item> items;
  final List<String> deletedItemIds;
  final bool membersChanged;
  final bool expensesChanged;
  final bool packingChanged;
  final bool journalChanged;

  factory ChangesPayload.fromJson(Map<String, dynamic> json) => ChangesPayload(
    serverTime: json['server_time'] as String,
    tripJson: json['trip'] as Map<String, dynamic>?,
    items: [for (final i in json['items'] as List) Item.fromJson(i as Map<String, dynamic>)],
    deletedItemIds: [for (final id in json['deleted_item_ids'] as List) id as String],
    membersChanged: json['members_changed'] as bool,
    expensesChanged: (json['expenses_changed'] as bool?) ?? false,
    packingChanged: (json['packing_changed'] as bool?) ?? false,
    journalChanged: (json['journal_changed'] as bool?) ?? false,
  );
}

/// Where a new item on a day most likely starts: when the day's last item ends (or an hour
/// after it starts), 08:00 on an empty day; never later than 23:00.
ClockTime suggestedStart(List<Item> dayItems) {
  if (dayItems.isEmpty) return ClockTime.hm(8, 0);
  var latest = 0;
  for (final item in dayItems) {
    final end = item.endTime?.minutes ?? item.startTime.minutes + 60;
    if (end > latest) latest = end;
  }
  return ClockTime(latest > 23 * 60 ? 23 * 60 : latest);
}

/// Sum of the estimated costs of [items], or null when none has a cost.
int? totalCost(Iterable<Item> items) {
  int? sum;
  for (final item in items) {
    if (item.estCostVnd case final cost?) sum = (sum ?? 0) + cost;
  }
  return sum;
}
