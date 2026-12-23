import 'dart:convert';
import 'manifest.dart';
import 'plugin_rules.dart'
    show pluginError, substitutePluginVariables, checkedHttpsUri;

export '../rss/feed_identity.dart' show pluginIdentityKey, pluginFeedId;

/// UTF-8 percent encoding (RFC 3986 unreserved characters only).
String encodePluginVariable(String value) {
  const digits = '0123456789ABCDEF';
  final output = StringBuffer();
  for (final b in utf8.encode(value)) {
    if ((b >= 65 && b <= 90) ||
        (b >= 97 && b <= 122) ||
        (b >= 48 && b <= 57) ||
        b == 45 ||
        b == 46 ||
        b == 95 ||
        b == 126) {
      output.writeCharCode(b);
    } else {
      output.write('%${digits[b >> 4]}${digits[b & 15]}');
    }
  }
  return output.toString();
}

/// The manifest has already been validated; still check the final address and
/// reject path-dot replacements before Uri can canonicalize them.
Uri expandPluginUrl(
  PluginManifest manifest,
  PluginEndpoint endpoint,
  Map<String, String> parameters, {
  int page = 1,
  String? guid,
  String? link,
}) {
  final values = manifest.effectiveParameters(parameters);
  final template = endpoint.request.url;
  if (template == '{{link}}') {
    if (link == null || link.trim().isEmpty) {
      pluginError('detail.request.url', '文章没有有效链接');
    }
    final uri = checkedHttpsUri(link, 'detail.request.url');
    if (!manifest.permits(uri)) pluginError('detail.request.url', '未声明的来源');
    return uri.removeFragment();
  }
  if (page < 1) pluginError('list.request.url', '页码必须大于 0');
  final expanded = substitutePluginVariables(template, (variable) {
    if (variable.startsWith('params.')) {
      final value = values[variable.substring(7)];
      if (value == null) pluginError('request.url', '未声明变量：$variable');
      return encodePluginVariable(value);
    }
    if (variable == 'page') return page.toString();
    if (variable == 'page0') return (page - 1).toString();
    if (variable == 'guid' && guid != null && guid.trim().isNotEmpty) {
      return encodePluginVariable(guid);
    }
    pluginError('request.url', '缺少变量：$variable');
  });
  return _checkedExpandedUrl(manifest, expanded, 'request.url');
}

/// Field templates transform an extracted value into a public, origin-scoped
/// HTTPS address. Only a single manifest-validated {{value}} placeholder
/// is supported. Substitution is never recursive.
Uri expandPluginFieldUrl(
  PluginManifest manifest,
  String template,
  String value,
) {
  final expanded = substitutePluginVariables(template, (variable) {
    if (variable != 'value') pluginError('fields.urlTemplate', '不允许的变量');
    return encodePluginVariable(value);
  });
  return _checkedExpandedUrl(
    manifest,
    expanded,
    'fields.urlTemplate',
    rejectEmbeddedDot: true,
  );
}

Uri _checkedExpandedUrl(
  PluginManifest manifest,
  String expanded,
  String field, {
  bool rejectEmbeddedDot = false,
}) {
  if (expanded.length > 16 * 1024) pluginError(field, '展开地址过长');
  final authorityEnd = expanded.indexOf(RegExp(r'[/\?]'), 'https://'.length);
  if (authorityEnd >= 0 && expanded[authorityEnd] == '/') {
    final path = expanded.substring(authorityEnd).split('?').first;
    for (final segment in path.split('/')) {
      String decoded;
      try {
        decoded = Uri.decodeComponent(segment);
      } on FormatException {
        pluginError(field, '路径编码无效');
      }
      if (decoded == '.' ||
          decoded == '..' ||
          (rejectEmbeddedDot &&
              decoded
                  .split(RegExp(r'[/\\]'))
                  .any((part) => part == '.' || part == '..'))) {
        pluginError(field, '禁止替换形成点路径段');
      }
    }
  }
  final result = checkedHttpsUri(expanded, field);
  if (!manifest.permits(result)) pluginError(field, '未声明的来源');
  return result;
}
