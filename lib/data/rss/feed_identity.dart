import 'dart:convert';
import 'package:crypto/crypto.dart';

String feedIdForUrl(String url) =>
    'f_${sha1.convert(utf8.encode(url)).toString().substring(0, 16)}';
String articleIdForGuid(String feedId, String guid) =>
    'a_${sha1.convert(utf8.encode('$feedId|$guid')).toString().substring(0, 20)}';

String feedIdentityForUrl(String url) => 'standard:$url';

/// The plugin parser resolves defaults and validates values first; canonical
/// ASCII key ordering and normalized strings ensure stable identity on devices.
String pluginIdentityKey(
  String pluginId,
  Map<String, String> effectiveParameters,
) {
  final keys = effectiveParameters.keys.toList()..sort();
  final canonical = jsonEncode([
    pluginId,
    [
      for (final key in keys) [key, effectiveParameters[key]!.trim()],
    ],
  ]);
  return 'plugin:${sha256.convert(utf8.encode(canonical))}';
}

String pluginFeedId(String pluginId, Map<String, String> effectiveParameters) =>
    pluginIdentityKey(pluginId, effectiveParameters);
