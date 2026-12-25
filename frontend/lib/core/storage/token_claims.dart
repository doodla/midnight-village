import 'dart:convert';

/// What the server wrote in the token [jwt] as [name]; null when it cannot
/// be read.
Object? tokenClaim(String jwt, String name) {
  final parts = jwt.split('.');
  if (parts.length != 3) return null;
  try {
    final payload = json.decode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return payload is Map ? payload[name] : null;
  } on FormatException {
    return null;
  }
}

/// Whose sign-in the token [jwt] is, by its own word; null when it cannot be
/// read.
String? tokenOwner(String jwt) => switch (tokenClaim(jwt, 'user_id')) {
  null => null,
  final id => '$id',
};

/// When the access token [jwt] stops working, as the server wrote it in the
/// token (its `exp`); null when the token cannot be read (then it is used
/// as it is, and a refusal is renewed by `AuthInterceptor`).
DateTime? accessTokenExpiry(String jwt) {
  final exp = tokenClaim(jwt, 'exp');
  if (exp is! num) return null;
  return DateTime.fromMillisecondsSinceEpoch((exp * 1000).round(), isUtc: true);
}
