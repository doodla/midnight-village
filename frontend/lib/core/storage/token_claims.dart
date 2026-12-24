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
