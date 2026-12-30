import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// A canned response; `body` is encoded as JSON unless it is null.
class FakeResponse {
  const FakeResponse(this.status, [this.body]);

  final int status;
  final Object? body;
}

typedef FakeHandler = Future<FakeResponse> Function(RequestOptions request);

/// Answers Dio requests in memory and records them, instead of using the network.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  final FakeHandler handler;
  final List<RequestOptions> requests = [];

  int callsTo(String path) => requests.where((r) => r.path == path).length;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final response = await handler(options);
    final body = response.body == null ? '' : jsonEncode(response.body);
    return ResponseBody.fromString(
      body,
      response.status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> apiError(
  String code,
  String message, [
  Map<String, Object?> extra = const {},
]) => {
  'error': {'code': code, 'message': message, ...extra},
};

Map<String, Object?> tokenPairJson({
  String access = 'access-2',
  String refresh = 'refresh-2',
  String name = 'An',
}) => {
  'access_token': access,
  'refresh_token': refresh,
  'expires_in': 900,
  'user': meJson(name: name),
};

Map<String, Object?> meJson({String name = 'An'}) => {
  'id': '00000000-0000-0000-0000-000000000001',
  'email': 'an@example.com',
  'display_name': name,
  'avatar_url': null,
  'has_password': true,
  'has_google': false,
  'terms_version': 1,
  'accepted_terms_version': 1,
  'terms_accepted_at': '2026-12-30T12:00:00Z',
};
