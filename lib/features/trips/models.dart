import '../../core/format.dart';

/// A place: from Google (with [googlePlaceId]) or pinned by hand.
class Place {
  const Place({
    this.id,
    this.googlePlaceId,
    required this.name,
    this.address,
    required this.lat,
    required this.lng,
    this.primaryType,
    this.rating,
    this.ratingCount,
    this.photoName,
  });

  final String? id;
  final String? googlePlaceId;
  final String name;
  final String? address;
  final double lat;
  final double lng;
  final String? primaryType;
  final double? rating;
  final int? ratingCount;
  final String? photoName;

  factory Place.fromJson(Map<String, dynamic> json) => Place(
    id: json['id'] as String?,
    googlePlaceId: json['google_place_id'] as String?,
    name: json['name'] as String,
    address: json['address'] as String?,
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
    primaryType: json['primary_type'] as String?,
    rating: (json['rating'] as num?)?.toDouble(),
    ratingCount: json['rating_count'] as int?,
    photoName: json['photo_name'] as String?,
  );

  /// The `PlaceIn` body the API expects when attaching a place.
  Map<String, dynamic> toInput() => {
    'google_place_id': googlePlaceId,
    'name': name,
    'address': address,
    'lat': lat,
    'lng': lng,
    'primary_type': primaryType,
  };
}

class MemberAvatar {
  const MemberAvatar({required this.displayName, this.avatarUrl});

  final String displayName;
  final String? avatarUrl;

  factory MemberAvatar.fromJson(Map<String, dynamic> json) => MemberAvatar(
    displayName: json['display_name'] as String,
    avatarUrl: json['avatar_url'] as String?,
  );
}

/// owner > editor > viewer.
enum TripRole {
  owner('Chủ chuyến'),
  editor('Chỉnh sửa'),
  viewer('Chỉ xem');

  const TripRole(this.label);

  final String label;

  static TripRole parse(String value) =>
      TripRole.values.firstWhere((r) => r.name == value, orElse: () => TripRole.viewer);

  bool get canEdit => this != TripRole.viewer;
  bool get isOwner => this == TripRole.owner;
}

/// A trip as listed on the trips tab.
class TripSummary {
  const TripSummary({
    required this.id,
    required this.name,
    required this.provinceCode,
    required this.startDate,
    required this.endDate,
    required this.coverUrl,
    required this.myRole,
    required this.memberCount,
    required this.memberAvatars,
  });

  final String id;
  final String name;
  final String provinceCode;
  final DateTime startDate;
  final DateTime endDate;
  final String? coverUrl;
  final TripRole myRole;
  final int memberCount;
  final List<MemberAvatar> memberAvatars;

  factory TripSummary.fromJson(Map<String, dynamic> json) => TripSummary(
    id: json['id'] as String,
    name: json['name'] as String,
    provinceCode: json['province_code'] as String,
    startDate: parseApiDate(json['start_date'] as String),
    endDate: parseApiDate(json['end_date'] as String),
    coverUrl: json['cover_url'] as String?,
    myRole: TripRole.parse(json['my_role'] as String),
    memberCount: json['member_count'] as int,
    memberAvatars: [
      for (final a in json['member_avatars'] as List)
        MemberAvatar.fromJson(a as Map<String, dynamic>),
    ],
  );

  /// Not finished yet: upcoming or happening today.
  bool isCurrentOrUpcoming(DateTime today) => !endDate.isBefore(today);
}

/// Full trip, from `GET /trips/{id}`.
class Trip extends TripSummary {
  const Trip({
    required super.id,
    required super.name,
    required super.provinceCode,
    required super.startDate,
    required super.endDate,
    required super.coverUrl,
    required super.myRole,
    required super.memberCount,
    required super.memberAvatars,
    required this.destination,
    required this.ownerId,
    required this.version,
  });

  final Place? destination;
  final String ownerId;
  final int version;

  factory Trip.fromJson(Map<String, dynamic> json) {
    final summary = TripSummary.fromJson(json);
    final destination = json['destination'];
    return Trip(
      id: summary.id,
      name: summary.name,
      provinceCode: summary.provinceCode,
      startDate: summary.startDate,
      endDate: summary.endDate,
      coverUrl: summary.coverUrl,
      myRole: summary.myRole,
      memberCount: summary.memberCount,
      memberAvatars: summary.memberAvatars,
      destination: destination == null ? null : Place.fromJson(destination as Map<String, dynamic>),
      ownerId: json['owner_id'] as String,
      version: json['version'] as int,
    );
  }

  /// Every day of the trip, in order.
  List<DateTime> get days => [
    for (var i = 0; i < tripDays(startDate, endDate); i++)
      DateTime(startDate.year, startDate.month, startDate.day + i),
  ];
}

class Member {
  const Member({
    required this.userId,
    required this.displayName,
    required this.avatarUrl,
    required this.role,
    required this.joinedAt,
    this.blocked = false,
  });

  final String userId;
  final String displayName;
  final String? avatarUrl;
  final TripRole role;
  final DateTime joinedAt;
  final bool blocked;

  factory Member.fromJson(Map<String, dynamic> json) => Member(
    userId: json['user_id'] as String,
    displayName: json['display_name'] as String,
    avatarUrl: json['avatar_url'] as String?,
    role: TripRole.parse(json['role'] as String),
    joinedAt: DateTime.parse(json['joined_at'] as String),
    blocked: json['blocked'] as bool? ?? false,
  );
}

/// What the trip form sends. For edits, only changed fields are sent.
class TripDraft {
  const TripDraft({
    required this.name,
    required this.provinceCode,
    required this.startDate,
    required this.endDate,
    this.destination,
    this.coverKey,
  });

  final String name;
  final String provinceCode;
  final DateTime startDate;
  final DateTime endDate;
  final Place? destination;
  final String? coverKey;
}
