import 'dart:convert';
import 'dart:io';

import 'package:html/parser.dart' as html;

class PluginFormatException extends FormatException {
  PluginFormatException(this.path, String reason) : super('$path: $reason');
  final String path;
  @override
  String toString() => message;
}

Never pluginError(String path, String message) =>
    throw PluginFormatException(path, message);

/// Strict JSON object decoding for untrusted manifests. Dart's usual decoder
/// silently accepts duplicate keys; scan structure and use jsonDecode only for
/// individual escaped strings and primitive values.
Map<String, Object?> decodePluginObject(
  String source, {
  int maxBytes = 1024 * 1024,
  bool allowNull = false,
}) {
  if (source.length > maxBytes || utf8.encode(source).length > maxBytes) {
    pluginError(r'$', 'JSON 数据超过大小限制');
  }
  final result = _StrictDecoder(source, allowNull: allowNull).decode();
  if (result is! Map<String, Object?>) pluginError(r'$', '必须是 JSON 对象');
  return result;
}

class _StrictDecoder {
  _StrictDecoder(this.source, {required this.allowNull});
  final String source;
  final bool allowNull;
  int _i = 0;
  int get _peek => _i < source.length ? source.codeUnitAt(_i) : -1;
  void _skip() {
    while ([0x20, 0x09, 0x0a, 0x0d].contains(_peek)) {
      _i++;
    }
  }

  bool _take(int unit) {
    _skip();
    if (_peek != unit) return false;
    _i++;
    return true;
  }

  void _expect(int unit, String path) {
    if (!_take(unit)) pluginError(path, 'JSON 语法无效');
  }

  String _string(String path) {
    _skip();
    final start = _i;
    _expect(0x22, path);
    while (_i < source.length) {
      final unit = source.codeUnitAt(_i++);
      if (unit == 0x5c) {
        _i++;
      } else if (unit == 0x22) {
        try {
          return jsonDecode(source.substring(start, _i)) as String;
        } catch (_) {
          pluginError(path, 'JSON 字符串无效');
        }
      }
    }
    pluginError(path, '字符串未闭合');
  }

  Object? _value(String path, int depth) {
    if (depth > 64) pluginError(path, 'JSON 嵌套层数过多');
    _skip();
    if (_peek == 0x22) return _string(path);
    if (_take(0x7b)) {
      final result = <String, Object?>{};
      if (_take(0x7d)) return result;
      do {
        final key = _string(path);
        final child = '$path.$key';
        if (result.containsKey(key)) pluginError(child, '重复键');
        _expect(0x3a, child);
        result[key] = _value(child, depth + 1);
      } while (_take(0x2c));
      _expect(0x7d, path);
      return result;
    }
    if (_take(0x5b)) {
      final result = <Object?>[];
      if (_take(0x5d)) return result;
      do {
        result.add(_value('$path[${result.length}]', depth + 1));
      } while (_take(0x2c));
      _expect(0x5d, path);
      return result;
    }
    final start = _i;
    while (_peek != -1 &&
        ![0x20, 0x09, 0x0a, 0x0d, 0x2c, 0x7d, 0x5d].contains(_peek)) {
      _i++;
    }
    if (start == _i) pluginError(path, '缺少 JSON 值');
    try {
      final result = jsonDecode(source.substring(start, _i));
      if (result == null) {
        if (allowNull) return null;
        pluginError(path, '禁止显式 null');
      }
      if (result is! bool && result is! num) pluginError(path, 'JSON 值无效');
      if (result is num && !result.isFinite) pluginError(path, '数字无效');
      return result;
    } on PluginFormatException {
      rethrow;
    } catch (_) {
      pluginError(path, 'JSON 值无效');
    }
  }

  Object? decode() {
    final result = _value(r'$', 0);
    _skip();
    if (_i != source.length) pluginError(r'$', '多余 JSON 内容');
    return result;
  }
}

Map<String, Object?> checkedObject(
  Object? value,
  String path,
  Set<String> allowed, {
  Set<String> required = const {},
}) {
  if (value is! Map<String, Object?>) pluginError(path, '必须是对象');
  for (final key in value.keys) {
    if (!allowed.contains(key)) pluginError('$path.$key', '未知键');
  }
  for (final key in required) {
    if (!value.containsKey(key)) pluginError('$path.$key', '缺少必填字段');
  }
  return value;
}

String checkedString(Object? value, String path, {bool allowEmpty = false}) {
  if (value is! String || (!allowEmpty && value.trim().isEmpty)) {
    pluginError(path, '必须是非空字符串');
  }
  return value;
}

int checkedInteger(Object? value, String path, {int min = 0, int? max}) {
  if (value is! int || value < min || (max != null && value > max)) {
    pluginError(path, '整数超出允许范围');
  }
  return value;
}

List<Object?> checkedList(Object? value, String path, {bool nonEmpty = false}) {
  if (value is! List<Object?> || (nonEmpty && value.isEmpty)) {
    pluginError(path, nonEmpty ? '必须是非空数组' : '必须是数组');
  }
  return value;
}

bool checkedBool(Object? value, String path) {
  if (value is! bool) pluginError(path, '必须是布尔值');
  return value;
}

final pluginIdPattern = RegExp(r'^[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+$');
String checkedPluginId(Object? value, String path) {
  final id = checkedString(value, path);
  if (id.length > 128 || !pluginIdPattern.hasMatch(id)) {
    pluginError(path, '插件 ID 格式无效');
  }
  return id;
}

/// Validate syntactic URL and reject obviously non-public host names/literals.
/// DNS resolution and peer pinning must still be done by transport for every
/// redirect/request; a URL alone is never a proof of public reachability.
bool isPluginHttpsUri(Uri uri) {
  if (uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.authority.contains('@') ||
      uri.userInfo.isNotEmpty ||
      uri.port < 1 ||
      uri.port > 65535) {
    return false;
  }
  final host = uri.host.toLowerCase();
  if (host.endsWith('.') ||
      host == 'localhost' ||
      ['.localhost', '.local', '.internal', '.home.arpa'].any(host.endsWith)) {
    return false;
  }
  final ip = InternetAddress.tryParse(host);
  if (ip != null) {
    if (ip.isLoopback || ip.isLinkLocal || ip.isMulticast) return false;
    final a = ip.rawAddress;
    if (a.length == 4) {
      final first = a[0], second = a[1];
      return !(first == 0 ||
          first == 10 ||
          first == 127 ||
          first >= 224 ||
          (first == 100 && second >= 64 && second <= 127) ||
          (first == 169 && second == 254) ||
          (first == 172 && second >= 16 && second <= 31) ||
          (first == 192 &&
              (second == 168 || second == 0 || (second == 88 && a[2] == 99))) ||
          (first == 198 &&
              (second == 18 ||
                  second == 19 ||
                  (second == 51 && a[2] == 100))) ||
          (first == 203 && second == 0 && a[2] == 113));
    }
    // Only global unicast IPv6 excluding documentation, tunnel and
    // benchmarking/special-use prefixes. IPv4-mapped forms not accepted.
    return a.length == 16 &&
        a[0] >= 0x20 &&
        a[0] <= 0x3f &&
        !(a[0] == 0x20 &&
                (a[1] == 0x02 ||
                    (a[1] == 0x01 &&
                        (a[2] < 2 || (a[2] == 0x0d && a[3] == 0xb8)))) ||
            (a[0] == 0x3f && a[1] == 0xff));
  }
  // Reject non-canonical numeric IP spellings and single-label hosts.
  return host.contains('.') &&
      !RegExp(r'^[0-9.]+$').hasMatch(host) &&
      host
          .split('.')
          .every(
            (label) => RegExp(
              r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$',
            ).hasMatch(label),
          );
}

String pluginOrigin(Uri uri) =>
    'https://${uri.host.contains(':') ? '[${uri.host}]' : uri.host.toLowerCase()}${uri.port == 443 ? '' : ':${uri.port}'}';

Uri checkedHttpsUri(String value, String path) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !isPluginHttpsUri(uri) ||
      RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(value)) {
    pluginError(path, '必须是公网 HTTPS 地址');
  }
  return uri;
}

final _variablePattern = RegExp(r'\{\{([^{}]+)\}\}');
Iterable<String> pluginVariables(String template) =>
    _variablePattern.allMatches(template).map((match) => match.group(1)!);

String substitutePluginVariables(
  String template,
  String Function(String) replace,
) => template.replaceAllMapped(
  _variablePattern,
  (match) => replace(match.group(1)!),
);

/// Verify expressions, variable context, literal authority and origin. Dynamic
/// variables may only be present in the path or as part of a query value.
void validatePluginTemplate(
  String template,
  String path,
  Set<String> params,
  List<String> origins, {
  required bool detail,
}) {
  if (detail && template == '{{link}}') return;
  if (RegExp(r'%(?![0-9a-fA-F]{2})').hasMatch(template)) {
    pluginError(path, '模板中的百分号必须为完整 URL 编码');
  }
  final matches = _variablePattern.allMatches(template).toList();
  final preview = substitutePluginVariables(template, (_) => 'wepseed');
  if (preview.contains('{') || preview.contains('}')) {
    pluginError(path, '模板表达式无效');
  }
  final uri = checkedHttpsUri(preview, path);
  if (uri.hasFragment) pluginError(path, '请求地址禁止片段');
  if (!origins.contains(pluginOrigin(uri))) pluginError(path, '未声明的来源');
  final authorityEnd = template.indexOf(RegExp(r'[/\?#]'), 'https://'.length);
  final queryStart = template.indexOf('?');
  for (final match in matches) {
    final variable = match.group(1)!;
    final allowed =
        variable.startsWith('params.') &&
            params.contains(variable.substring(7)) ||
        (detail
            ? variable == 'guid'
            : variable == 'page' || variable == 'page0');
    if (!allowed) pluginError(path, '未声明或不允许的变量：$variable');
    if (authorityEnd == -1 || match.start < authorityEnd) {
      pluginError(path, '协议、主机和端口必须为字面量');
    }
    if (queryStart >= 0 && match.start > queryStart) {
      final before = template
          .substring(queryStart + 1, match.start)
          .split('&')
          .last;
      if (!before.contains('=')) pluginError(path, '变量仅允许在查询值中');
    }
  }
}

/// A deliberately tiny JSON path interpreter, no executable expressions.
List<Object> compilePluginJsonPath(String expression, String path) {
  if (!expression.startsWith(r'$') || expression.length > 4096) {
    pluginError(path, 'JSON 路径无效');
  }
  var pos = 1;
  final steps = <Object>[];
  while (pos < expression.length) {
    final c = expression[pos++];
    if (c == '.') {
      final m = RegExp(
        r'[A-Za-z_][A-Za-z0-9_]*',
      ).matchAsPrefix(expression, pos);
      if (m == null) pluginError(path, 'JSON 路径无效');
      steps.add(m.group(0)!);
      pos = m.end;
    } else if (c == '[') {
      if (pos < expression.length && expression[pos] == '"') {
        final start = pos++;
        var closed = false;
        while (pos < expression.length) {
          final ch = expression[pos++];
          if (ch == "\\") {
            pos++;
          } else if (ch == '"') {
            closed = true;
            break;
          }
        }
        if (!closed || pos > expression.length) pluginError(path, 'JSON 路径键无效');
        try {
          steps.add(jsonDecode(expression.substring(start, pos)) as String);
        } catch (_) {
          pluginError(path, 'JSON 路径键无效');
        }
      } else {
        final m = RegExp(r'0|[1-9][0-9]*').matchAsPrefix(expression, pos);
        if (m == null) pluginError(path, 'JSON 数组下标无效');
        final index = int.tryParse(m.group(0)!);
        if (index == null || index < 0) pluginError(path, 'JSON 数组下标无效');
        steps.add(index);
        pos = m.end;
      }
      if (pos >= expression.length || expression[pos++] != ']') {
        pluginError(path, 'JSON 路径无效');
      }
    } else {
      pluginError(path, 'JSON 路径无效');
    }
    if (steps.length > 64) pluginError(path, 'JSON 路径过深');
  }
  return List.unmodifiable(steps);
}

Object? readPluginJsonPath(
  Object? root,
  List<Object> steps,
  String path, {
  bool allowMissing = true,
}) {
  Object? current = root;
  for (final step in steps) {
    if (current == null && allowMissing) return null;
    if (step is String && current is Map<String, Object?>) {
      if (!current.containsKey(step) && !allowMissing) {
        pluginError(path, '路径不存在');
      }
      current = current[step];
    } else if (step is int && current is List) {
      if (step >= current.length) {
        if (allowMissing) return null;
        pluginError(path, '数组下标超出范围');
      }
      current = current[step];
    } else {
      pluginError(path, '路径与响应类型不匹配');
    }
  }
  return current;
}

String checkedSelector(Object? value, String path, {bool scope = false}) {
  final selector = checkedString(value, path);
  if (scope && selector == ':scope') return selector;
  if (selector.length > 4096) pluginError(path, 'CSS 选择器过长');
  // Validate pseudo-classes before the evaluator can short-circuit on an
  // unmatched preceding selector. Attribute values and escaped colon in
  // identifiers are not pseudo-classes.
  const allowed = {
    'root',
    'empty',
    'blank',
    'first-child',
    'last-child',
    'only-child',
    'not',
    'nth-child',
    'lang',
  };
  var inBracket = 0;
  int? quote;
  for (var i = 0; i < selector.length; i++) {
    final c = selector.codeUnitAt(i);
    if (c == 0x5c) {
      i++;
      continue;
    }
    if (quote != null) {
      if (c == quote) quote = null;
      continue;
    }
    if (c == 0x22 || c == 0x27) {
      quote = c;
    } else if (c == 0x5b) {
      inBracket++;
    } else if (c == 0x5d) {
      inBracket--;
    } else if (c == 0x3a && inBracket == 0) {
      final match = RegExp(r'[a-zA-Z-]+').matchAsPrefix(selector, i + 1);
      if (match == null || !allowed.contains(match.group(0)!.toLowerCase())) {
        pluginError(path, '不支持此 CSS 伪类');
      }
      final name = match.group(0)!.toLowerCase();
      if (name == 'nth-child' &&
          RegExp(r'\(\s*[1-9][0-9]*\s*\)').matchAsPrefix(selector, match.end) ==
              null) {
        pluginError(path, '仅支持数字 nth-child');
      }
      i = match.end - 1;
    }
  }
  try {
    html.parse('<div><span></span></div>').querySelectorAll(selector);
  } catch (_) {
    pluginError(path, 'CSS 选择器无效或不支持');
  }
  return selector;
}
