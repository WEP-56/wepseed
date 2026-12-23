import 'dart:convert';
import 'plugin_rules.dart';
export 'plugin_rules.dart'
    show PluginFormatException, isPluginHttpsUri, pluginOrigin;

class PluginParameter {
  const PluginParameter({
    required this.key,
    required this.label,
    required this.type,
    required this.options,
    this.defaultValue,
  });
  final String key;
  final String label;
  final String type;
  final List<String> options;
  final String? defaultValue;

  bool accepts(String value) =>
      value.trim().isNotEmpty &&
      (type == 'text' || options.contains(value.trim()));
}

class PluginWait {
  const PluginWait(this.selector, this.minCount, this.timeoutMs);
  final String selector;
  final int minCount;
  final int timeoutMs;
}

class PluginAction {
  const PluginAction(this.type, {this.selector, this.distance});
  final String type;
  final String? selector;
  final int? distance;
}

class PluginRequest {
  const PluginRequest({
    required this.url,
    required this.engine,
    required this.headers,
    required this.requiresLogin,
    required this.actions,
    this.waitFor,
  });
  final String url;
  final String engine;
  final Map<String, String> headers;
  final bool requiresLogin;
  final PluginWait? waitFor;
  final List<PluginAction> actions;
  String get method => 'GET';
}

class PluginFieldRule {
  const PluginFieldRule({
    this.selector,
    this.path,
    this.pathSteps,
    this.attr = 'text',
    this.remove = const [],
    this.pattern,
    this.group = 0,
    this.unit,
    this.value,
    this.urlTemplate,
  });
  final String? selector;
  final String? path;
  final List<Object>? pathSteps;
  final String attr;
  final List<String> remove;
  final String? pattern;
  final int group;
  final String? unit;
  final String? value;
  final String? urlTemplate;
}

class ResponsePolicy {
  const ResponsePolicy(this.field, this.limits, this.interactions);
  final String field;
  final Set<int> limits, interactions;
  factory ResponsePolicy.parse(Object? raw, String path) {
    final map = checkedObject(
      raw,
      path,
      {'field', 'rateLimited', 'needsAction'},
      required: {'field'},
    );
    Set<int> codes(String key) => checkedList(
      map[key] ?? const [],
      '$path.$key',
    ).map((v) => checkedInteger(v, '$path.$key', min: -2147483648)).toSet();
    final limits = codes('rateLimited'), actions = codes('needsAction');
    if (limits.intersection(actions).isNotEmpty) pluginError(path, '状态码不能重复归类');
    return ResponsePolicy(
      checkedString(map['field'], '$path.field'),
      limits,
      actions,
    );
  }
}

class PluginEndpoint {
  const PluginEndpoint({
    required this.request,
    required this.format,
    required this.fields,
    this.response,
    this.items,
    this.itemPathSteps,
    this.itemsMode = 'array',
    this.itemsRequirePathSteps,
  });
  final ResponsePolicy? response;
  final PluginRequest request;
  final String format;
  final String? items;
  final List<Object>? itemPathSteps;
  final String itemsMode;
  final List<Object>? itemsRequirePathSteps;
  final Map<String, List<PluginFieldRule>> fields;
}

class PluginManifest {
  PluginManifest._({
    required this.id,
    required this.version,
    required this.name,
    required this.origins,
    required this.parameters,
    required this.list,
    required this.minIntervalMinutes,
    required this.rawJson,
    this.author,
    this.description,
    this.homepage,
    this.icon,
    this.detail,
  });

  final String id;
  final String version;
  final String name;
  final String? author;
  final String? description;
  final String? homepage;
  final String? icon;
  final List<String> origins;
  final List<PluginParameter> parameters;
  final PluginEndpoint list;
  final PluginEndpoint? detail;
  final int minIntervalMinutes;
  final String rawJson;
  int get schemaVersion => 1;
  bool get hasPagination =>
      pluginVariables(list.request.url).any((v) => v == 'page' || v == 'page0');
  bool get usesWebView =>
      list.request.engine == 'webview' || detail?.request.engine == 'webview';
  bool get requiresLogin =>
      list.request.requiresLogin || detail?.request.requiresLogin == true;
  bool permits(Uri uri) =>
      isPluginHttpsUri(uri) && origins.contains(pluginOrigin(uri));

  /// Values never silently follow a changed default after first confirmation:
  /// callers persist this resolved mapping.
  Map<String, String> effectiveParameters(Map<String, String> supplied) {
    final result = <String, String>{};
    final ordered = parameters.toList()..sort((a, b) => a.key.compareTo(b.key));
    final keys = ordered.map((p) => p.key).toSet();
    for (final key in supplied.keys) {
      if (!keys.contains(key)) pluginError('parameters.$key', '未知参数');
    }
    for (final param in ordered) {
      final value = (supplied[param.key] ?? param.defaultValue ?? '').trim();
      if (!param.accepts(value)) {
        pluginError('parameters.${param.key}', '参数缺失或不合法');
      }
      result[param.key] = value;
    }
    return Map.unmodifiable(result);
  }

  /// Compare installed schema and saved values with the candidate update.
  bool isParameterCompatibleWith(
    PluginManifest next,
    Iterable<Map<String, String>> savedValues,
  ) {
    final old = {for (final p in parameters) p.key: p};
    final newer = {for (final p in next.parameters) p.key: p};
    if (old.length != newer.length) return false;
    for (final key in old.keys) {
      if (newer[key]?.type != old[key]!.type) return false;
    }
    for (final values in savedValues) {
      // Every saved value must exist; update must not substitute defaults.
      if (values.length != old.length ||
          !values.keys.toSet().containsAll(old.keys)) {
        return false;
      }
      try {
        next.effectiveParameters(values);
      } on FormatException {
        return false;
      }
    }
    return true;
  }

  bool hasExpandedPermissionsFrom(PluginManifest previous) {
    if (!previous.origins.toSet().containsAll(origins)) return true;
    bool expanded(PluginEndpoint? current, PluginEndpoint? old) {
      if (current == null) return false;
      if (current.request.engine != 'webview') return false;
      if (old?.request.engine != 'webview') return true;
      if (current.request.requiresLogin && !old!.request.requiresLogin) {
        return true;
      }
      final actions = old!.request.actions.map((a) => a.type).toSet();
      return !actions.containsAll(current.request.actions.map((a) => a.type));
    }

    return expanded(list, previous.list) || expanded(detail, previous.detail);
  }

  static PluginManifest parse(String source) {
    const path = r'$';
    final map = checkedObject(
      decodePluginObject(source),
      path,
      {
        'schemaVersion',
        'id',
        'version',
        'name',
        'author',
        'description',
        'homepage',
        'icon',
        'origins',
        'parameters',
        'list',
        'detail',
        'refresh',
      },
      required: {'schemaVersion', 'id', 'version', 'name', 'origins', 'list'},
    );
    if (map['schemaVersion'] is! int || map['schemaVersion'] != 1) {
      pluginError(r'$.schemaVersion', '不支持的协议版本');
    }
    final id = checkedPluginId(map['id'], r'$.id');
    final version = checkedString(map['version'], r'$.version');
    _checkVersion(version, r'$.version');
    final name = checkedString(map['name'], r'$.name').trim();
    final origins = <String>[];
    for (final (i, value) in checkedList(
      map['origins'],
      r'$.origins',
      nonEmpty: true,
    ).indexed) {
      final p = '$path.origins[$i]';
      final s = checkedString(value, p);
      final u = checkedHttpsUri(s, p);
      if (u.path.isNotEmpty || u.hasQuery || u.hasFragment) {
        pluginError(p, '必须是精确 HTTPS 来源，不含路径、查询或片段');
      }
      final normalized = pluginOrigin(u);
      if (origins.contains(normalized)) pluginError(p, '重复来源');
      origins.add(normalized);
    }
    String? metadata(String key) => map.containsKey(key)
        ? checkedString(map[key], '$path.$key', allowEmpty: true)
        : null;
    String? urlMetadata(String key) {
      if (!map.containsKey(key)) return null;
      final p = '$path.$key';
      final u = checkedHttpsUri(checkedString(map[key], p), p);
      if (!origins.contains(pluginOrigin(u))) pluginError(p, '未声明的来源');
      return u.toString();
    }

    final parameters = <PluginParameter>[];
    final keys = <String>{};
    if (map.containsKey('parameters')) {
      for (final (i, value) in checkedList(
        map['parameters'],
        '$path.parameters',
      ).indexed) {
        final p = '$path.parameters[$i]';
        final m = checkedObject(
          value,
          p,
          {'key', 'label', 'type', 'options', 'default'},
          required: {'key', 'label', 'type'},
        );
        final key = checkedString(m['key'], '$p.key');
        if (!RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(key) ||
            !keys.add(key)) {
          pluginError('$p.key', '无效或重复参数键');
        }
        final type = checkedString(m['type'], '$p.type');
        if (type != 'text' && type != 'select') {
          pluginError('$p.type', '未知参数类型');
        }
        final options = <String>[];
        if (type == 'select') {
          for (final (j, raw) in checkedList(
            m['options'],
            '$p.options',
            nonEmpty: true,
          ).indexed) {
            final option = checkedString(raw, '$p.options[$j]').trim();
            if (options.contains(option)) pluginError('$p.options[$j]', '重复选项');
            options.add(option);
          }
        } else if (m.containsKey('options')) {
          pluginError('$p.options', '只有 select 参数可以提供 options');
        }
        final param = PluginParameter(
          key: key,
          label: checkedString(m['label'], '$p.label').trim(),
          type: type,
          options: List.unmodifiable(options),
          defaultValue: m.containsKey('default')
              ? checkedString(m['default'], '$p.default').trim()
              : null,
        );
        if (param.defaultValue != null && !param.accepts(param.defaultValue!)) {
          pluginError('$p.default', '默认值不合法');
        }
        parameters.add(param);
      }
    }
    final list = _endpoint(
      map['list'],
      '$path.list',
      keys,
      origins,
      detail: false,
    );
    final detail = map.containsKey('detail')
        ? _endpoint(map['detail'], '$path.detail', keys, origins, detail: true)
        : null;
    if (detail?.request.url == '{{link}}' && !list.fields.containsKey('link')) {
      pluginError('$path.list.fields.link', '详情使用 {{link}}，列表必须声明 link');
    }
    var minInterval = 15;
    if (map.containsKey('refresh')) {
      final m = checkedObject(map['refresh'], '$path.refresh', {
        'minIntervalMinutes',
      });
      if (m.containsKey('minIntervalMinutes')) {
        final requested = checkedInteger(
          m['minIntervalMinutes'],
          '$path.refresh.minIntervalMinutes',
          min: 1,
        );
        if (requested > 15) minInterval = requested;
      }
    }
    return PluginManifest._(
      id: id,
      version: version,
      name: name,
      author: metadata('author'),
      description: metadata('description'),
      homepage: urlMetadata('homepage'),
      icon: urlMetadata('icon'),
      origins: List.unmodifiable(origins),
      parameters: List.unmodifiable(parameters),
      list: list,
      detail: detail,
      minIntervalMinutes: minInterval,
      rawJson: source,
    );
  }
}

void _checkVersion(String version, String path) {
  if (!RegExp(
    r'^(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)$',
  ).hasMatch(version)) {
    pluginError(path, '版本必须为无前导零的三段整数');
  }
}

int comparePluginVersions(String a, String b) {
  _checkVersion(a, 'version');
  _checkVersion(b, 'version');
  final av = a.split('.');
  final bv = b.split('.');
  for (var i = 0; i < 3; i++) {
    // Compare digits without overflow (the protocol permits arbitrary integers).
    final length = av[i].length.compareTo(bv[i].length);
    if (length != 0) return length;
    final cmp = av[i].compareTo(bv[i]);
    if (cmp != 0) return cmp;
  }
  return 0;
}

const _listFields = {
  'title',
  'guid',
  'link',
  'author',
  'summary',
  'publishedAt',
  'contentHtml',
  'contentText',
  'imageUrl',
  'mediaType',
  'enclosureUrl',
  'enclosureMime',
  'enclosureLength',
  'durationSeconds',
};

PluginEndpoint _endpoint(
  Object? raw,
  String p,
  Set<String> params,
  List<String> origins, {
  required bool detail,
}) {
  final keys = {'request', 'format', 'fields', if (!detail) 'items'};
  final m = checkedObject(raw, p, {
    ...keys,
    'response',
    if (!detail) ...{'itemsMode', 'itemsRequire'},
  }, required: keys);
  final format = checkedString(m['format'], '$p.format');
  if (format != 'html' && format != 'json') {
    pluginError('$p.format', '仅支持 html / json');
  }
  final request = _request(
    m['request'],
    '$p.request',
    params,
    origins,
    detail: detail,
  );
  if (request.engine == 'webview' && format != 'html') {
    pluginError('$p.format', 'WebView 仅支持 HTML');
  }
  final items = detail ? null : checkedString(m['items'], '$p.items');
  var itemsMode = 'array';
  List<Object>? requireSteps;
  if (m.containsKey('itemsMode')) {
    if (format != 'json') pluginError('$p.itemsMode', '仅 JSON 列表支持此字段');
    itemsMode = checkedString(m['itemsMode'], '$p.itemsMode');
    if (itemsMode != 'array' && itemsMode != 'entries') {
      pluginError('$p.itemsMode', '仅支持 array / entries');
    }
  }
  if (m.containsKey('itemsRequire')) {
    if (format != 'json') pluginError('$p.itemsRequire', '仅 JSON 列表支持此字段');
    requireSteps = compilePluginJsonPath(
      checkedString(m['itemsRequire'], '$p.itemsRequire'),
      '$p.itemsRequire',
    );
  }
  List<Object>? itemSteps;
  if (items != null) {
    if (format == 'html') {
      checkedSelector(items, '$p.items');
    } else {
      itemSteps = compilePluginJsonPath(items, '$p.items');
    }
  }
  final fields = checkedObject(
    m['fields'],
    '$p.fields',
    detail ? {'contentHtml', 'contentText'} : _listFields,
    required: detail ? {} : {'title'},
  );
  if (fields.isEmpty) pluginError('$p.fields', '至少提供一个正文规则');
  if (!detail && !fields.containsKey('guid') && !fields.containsKey('link')) {
    pluginError('$p.fields', '必须声明 guid 或 link');
  }
  final rules = <String, List<PluginFieldRule>>{};
  for (final entry in fields.entries) {
    final field = entry.key, path = '$p.fields.${entry.key}';
    final rawRule = entry.value;
    if (rawRule is List) {
      if (rawRule.isEmpty) pluginError(path, '回退规则不能为空');
      rules[field] = List.unmodifiable([
        for (final (i, rule) in rawRule.indexed)
          _rule(rule, '$path[$i]', field, format, origins),
      ]);
    } else {
      rules[field] = List.unmodifiable([
        _rule(rawRule, path, field, format, origins),
      ]);
    }
  }
  if (m.containsKey('response') && format != 'json') {
    pluginError('$p.response', '仅支持 JSON');
  }
  return PluginEndpoint(
    response: m.containsKey('response')
        ? ResponsePolicy.parse(m['response'], '$p.response')
        : null,
    request: request,
    format: format,
    items: items,
    itemPathSteps: itemSteps,
    itemsMode: itemsMode,
    itemsRequirePathSteps: requireSteps,
    fields: Map.unmodifiable(rules),
  );
}

PluginFieldRule _rule(
  Object? raw,
  String p,
  String field,
  String format,
  List<String> origins,
) {
  final isHtml = format == 'html';
  final key = isHtml ? 'selector' : 'path';
  final m = checkedObject(raw, p, {
    key,
    'value',
    if (isHtml) ...{'attr', 'remove'},
    if (const {'link', 'imageUrl', 'enclosureUrl'}.contains(field))
      'urlTemplate',
    'pattern',
    'group',
    if (field == 'publishedAt') 'unit',
  });
  final hasLiteral = m.containsKey('value');
  if (hasLiteral == m.containsKey(key)) {
    pluginError(p, '必须且仅能指定 $key 或 value');
  }
  if (hasLiteral && (m.containsKey('attr') || m.containsKey('remove'))) {
    pluginError(p, '字面量不能与 attr 或 remove 同用');
  }
  final literal = hasLiteral ? checkedString(m['value'], '$p.value') : null;
  final path = isHtml || hasLiteral
      ? null
      : checkedString(m['path'], '$p.path');
  final selector = isHtml && !hasLiteral
      ? checkedSelector(m['selector'], '$p.selector', scope: true)
      : null;
  final urlTemplate = m.containsKey('urlTemplate')
      ? checkedString(m['urlTemplate'], '$p.urlTemplate')
      : null;
  if (urlTemplate != null) {
    final variables = pluginVariables(urlTemplate).toList();
    if (variables.length != 1 || variables.single != 'value') {
      pluginError('$p.urlTemplate', '必须且仅能包含一个 {{value}}');
    }
    validatePluginTemplate(
      urlTemplate.replaceAll('{{value}}', '{{params.value}}'),
      '$p.urlTemplate',
      {'value'},
      origins,
      detail: false,
    );
  }
  final attr = m.containsKey('attr')
      ? checkedString(m['attr'], '$p.attr')
      : 'text';
  final remove = <String>[];
  if (m.containsKey('remove')) {
    for (final (i, value) in checkedList(m['remove'], '$p.remove').indexed) {
      remove.add(checkedSelector(value, '$p.remove[$i]'));
    }
  }
  final pattern = m.containsKey('pattern')
      ? checkedString(m['pattern'], '$p.pattern', allowEmpty: true)
      : null;
  final group = m.containsKey('group')
      ? checkedInteger(m['group'], '$p.group')
      : 0;
  if (m.containsKey('group') && pattern == null) {
    pluginError('$p.group', '须与 pattern 同时使用');
  }
  if (pattern != null) {
    if (pattern.length > 4096) pluginError('$p.pattern', '正则表达式过长');
    try {
      RegExp(pattern);
      // Empty first branch executes no untrusted expression, while allowing
      // Dart's compiled pattern to report the number of capture groups.
      final count = RegExp('(?:)|(?:$pattern)').firstMatch('')!.groupCount;
      if (group > count) pluginError('$p.group', '捕获组不存在');
    } on PluginFormatException {
      rethrow;
    } catch (_) {
      pluginError('$p.pattern', '正则表达式无效');
    }
  }
  final unit = m.containsKey('unit')
      ? checkedString(m['unit'], '$p.unit')
      : null;
  if (unit != null && unit != 's' && unit != 'ms') {
    pluginError('$p.unit', '仅支持 s / ms');
  }
  return PluginFieldRule(
    selector: selector,
    path: path,
    pathSteps: path == null ? null : compilePluginJsonPath(path, '$p.path'),
    attr: attr,
    remove: List.unmodifiable(remove),
    pattern: pattern,
    group: group,
    unit: unit,
    value: literal,
    urlTemplate: urlTemplate,
  );
}

PluginRequest _request(
  Object? raw,
  String p,
  Set<String> params,
  List<String> origins, {
  required bool detail,
}) {
  final m = checkedObject(
    raw,
    p,
    {
      'url',
      'engine',
      'method',
      'headers',
      'waitFor',
      'actions',
      'requiresLogin',
    },
    required: {'url'},
  );
  final url = checkedString(m['url'], '$p.url');
  validatePluginTemplate(url, '$p.url', params, origins, detail: detail);
  final engine = m.containsKey('engine')
      ? checkedString(m['engine'], '$p.engine')
      : 'http';
  if (engine != 'http' && engine != 'webview') {
    pluginError('$p.engine', '未知执行引擎');
  }
  if (m.containsKey('method') && m['method'] != 'GET') {
    pluginError('$p.method', '仅支持 GET');
  }
  final headers = <String, String>{};
  if (m.containsKey('headers')) {
    if (engine != 'http') pluginError('$p.headers', '仅 HTTP 支持 headers');
    final rawHeaders = m['headers'];
    if (rawHeaders is! Map<String, Object?>) pluginError('$p.headers', '必须是对象');
    for (final entry in rawHeaders.entries) {
      final name = entry.key.toLowerCase();
      final path = '$p.headers.${entry.key}';
      if (!{'accept', 'accept-language'}.contains(name)) {
        pluginError(path, '请求头不允许');
      }
      if (headers.containsKey(name)) pluginError(path, '重复请求头');
      final v = checkedString(entry.value, path, allowEmpty: true);
      if (RegExp(r'[\x00-\x08\x0a-\x1f\x7f]').hasMatch(v)) {
        pluginError(path, '请求头含非法字符');
      }
      headers[name] = v;
    }
  }
  PluginWait? waitFor;
  final actions = <PluginAction>[];
  var requiresLogin = false;
  if (engine == 'http') {
    for (final key in ['waitFor', 'actions', 'requiresLogin']) {
      if (m.containsKey(key)) pluginError('$p.$key', '仅 WebView 支持此字段');
    }
  } else {
    final w = checkedObject(
      m['waitFor'],
      '$p.waitFor',
      {'selector', 'minCount', 'timeoutMs'},
      required: {'selector'},
    );
    waitFor = PluginWait(
      checkedSelector(w['selector'], '$p.waitFor.selector'),
      w.containsKey('minCount')
          ? checkedInteger(w['minCount'], '$p.waitFor.minCount', min: 1)
          : 1,
      w.containsKey('timeoutMs')
          ? checkedInteger(
              w['timeoutMs'],
              '$p.waitFor.timeoutMs',
              min: 1000,
              max: 30000,
            )
          : 15000,
    );
    if (m.containsKey('requiresLogin')) {
      requiresLogin = checkedBool(m['requiresLogin'], '$p.requiresLogin');
    }
    if (m.containsKey('actions')) {
      final list = checkedList(m['actions'], '$p.actions');
      if (list.length > 5) pluginError('$p.actions', '最多 5 个动作');
      var distance = 0;
      for (final (i, rawAction) in list.indexed) {
        final q = '$p.actions[$i]';
        if (rawAction is! Map<String, Object?>) pluginError(q, '必须是对象');
        final type = checkedString(rawAction['type'], '$q.type');
        if (type == 'scroll') {
          final a = checkedObject(
            rawAction,
            q,
            {'type', 'distance'},
            required: {'type', 'distance'},
          );
          final d = checkedInteger(
            a['distance'],
            '$q.distance',
            min: 1,
            max: 2000,
          );
          distance += d;
          if (distance > 5000) pluginError('$q.distance', '累计滚动超过 5000 像素');
          actions.add(PluginAction(type, distance: d));
        } else if (type == 'expand' || type == 'waitFor') {
          final a = checkedObject(
            rawAction,
            q,
            {'type', 'selector'},
            required: {'type', 'selector'},
          );
          actions.add(
            PluginAction(
              type,
              selector: checkedSelector(a['selector'], '$q.selector'),
            ),
          );
        } else {
          pluginError('$q.type', '不允许的动作');
        }
      }
    }
  }
  return PluginRequest(
    url: url,
    engine: engine,
    headers: Map.unmodifiable(headers),
    requiresLogin: requiresLogin,
    actions: List.unmodifiable(actions),
    waitFor: waitFor,
  );
}

/// Repositories are directories only. A listed plugin must be downloaded and
/// revalidated independently before its permissions are confirmed.
class PluginIndexEntry {
  const PluginIndexEntry(this.id, this.name, this.url);
  final String id;
  final String name;
  final Uri url;
}

class PluginRepositoryIndex {
  const PluginRepositoryIndex(this.name, this.plugins);
  final String name;
  final List<PluginIndexEntry> plugins;

  static PluginRepositoryIndex parse(String source, Uri finalUrl) {
    const p = r'$';
    if (!isPluginHttpsUri(finalUrl) ||
        finalUrl.hasFragment ||
        !finalUrl.path.endsWith('/index.json')) {
      pluginError(p, '仓库必须为 HTTPS /index.json 直链');
    }
    const keys = {'schemaVersion', 'type', 'name', 'plugins'};
    final m = checkedObject(
      decodePluginObject(source),
      p,
      keys,
      required: keys,
    );
    if (m['schemaVersion'] is! int ||
        m['schemaVersion'] != 1 ||
        m['type'] != 'wepseed-plugin-index') {
      pluginError(p, '仓库协议版本或类型无效');
    }
    final name = checkedString(m['name'], '$p.name').trim();
    final items = <PluginIndexEntry>[];
    final ids = <String>{};
    const entryKeys = {'id', 'name', 'url'};
    for (final (i, raw) in checkedList(m['plugins'], '$p.plugins').indexed) {
      final path = '$p.plugins[$i]';
      final e = checkedObject(raw, path, entryKeys, required: entryKeys);
      final id = checkedPluginId(e['id'], '$path.id');
      if (!ids.add(id)) pluginError('$path.id', '仓库重复插件 ID');
      final s = checkedString(e['url'], '$path.url');
      final ref = Uri.tryParse(s);
      if (ref == null || RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(s)) {
        pluginError('$path.url', '无效插件链接');
      }
      final uri = finalUrl.resolveUri(ref);
      if (!isPluginHttpsUri(uri) ||
          uri.hasFragment ||
          !uri.path.endsWith('.json')) {
        pluginError('$path.url', '插件必须为 HTTPS .json 直链');
      }
      items.add(
        PluginIndexEntry(
          id,
          checkedString(e['name'], '$path.name').trim(),
          uri,
        ),
      );
    }
    return PluginRepositoryIndex(name, List.unmodifiable(items));
  }
}

/// Canonical content comparison ignores JSON whitespace and object key order
/// without ignoring changes to the contents or ordered arrays.
String canonicalPluginJson(String source) {
  Object? order(Object? value) {
    if (value is Map<String, Object?>) {
      final keys = value.keys.toList()..sort();
      return {for (final key in keys) key: order(value[key])};
    }
    if (value is List) return value.map(order).toList();
    return value;
  }

  return jsonEncode(order(decodePluginObject(source)));
}
