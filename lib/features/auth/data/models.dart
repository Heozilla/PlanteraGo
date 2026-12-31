/// The signed-in user, as returned by `GET /me` and with every token pair.
class Me {
  const Me({
    required this.id,
    required this.email,
    required this.displayName,
    required this.avatarUrl,
    required this.hasPassword,
    required this.hasGoogle,
    this.termsVersion,
    this.acceptedTermsVersion,
    this.termsAcceptedAt,
  });

  final String id;
  final String email;
  final String displayName;
  final String? avatarUrl;
  final bool hasPassword;
  final bool hasGoogle;
  final int? termsVersion;
  final int? acceptedTermsVersion;
  final String? termsAcceptedAt;

  bool get hasAcceptedTerms =>
      termsVersion != null && acceptedTermsVersion == termsVersion && termsAcceptedAt != null;

  factory Me.fromJson(Map<String, dynamic> json) => Me(
    id: json['id'] as String,
    email: json['email'] as String,
    displayName: json['display_name'] as String,
    avatarUrl: json['avatar_url'] as String?,
    hasPassword: json['has_password'] as bool? ?? false,
    hasGoogle: json['has_google'] as bool? ?? false,
    termsVersion: json['terms_version'] as int?,
    acceptedTermsVersion: json['accepted_terms_version'] as int?,
    termsAcceptedAt: json['terms_accepted_at'] as String?,
  );

  Me copyWith({String? displayName, String? avatarUrl, bool? hasPassword}) => Me(
    id: id,
    email: email,
    displayName: displayName ?? this.displayName,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    hasPassword: hasPassword ?? this.hasPassword,
    hasGoogle: hasGoogle,
    termsVersion: termsVersion,
    acceptedTermsVersion: acceptedTermsVersion,
    termsAcceptedAt: termsAcceptedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'display_name': displayName,
    'avatar_url': avatarUrl,
    'has_password': hasPassword,
    'has_google': hasGoogle,
    'terms_version': termsVersion,
    'accepted_terms_version': acceptedTermsVersion,
    'terms_accepted_at': termsAcceptedAt,
  };
}

class TokenPair {
  const TokenPair({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.user,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final Me user;

  factory TokenPair.fromJson(Map<String, dynamic> json) => TokenPair(
    accessToken: json['access_token'] as String,
    refreshToken: json['refresh_token'] as String,
    expiresIn: json['expires_in'] as int,
    user: Me.fromJson(json['user'] as Map<String, dynamic>),
  );
}
