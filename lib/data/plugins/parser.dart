import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;

import '../models/models.dart';
import '../rss/rss_models.dart';
import 'manifest.dart';
import 'template.dart' show expandPluginFieldUrl;
import 'plugin_rules.dart' show pluginError, readPluginJsonPath;

class PluginListResult {
  const PluginListResult({
    required this.feed,
    required this.skipped,
    required this.duplicateCount,
    required this.missingPublishedAt,
  });
  final ParsedFeed feed;
  final int skipped;
  final int duplicateCount;
  final Set<String> missingPublishedAt;
}

class PluginDetailResult {
  const PluginDetailResult({
    required this.contentHtml,
    required this.contentText,
  });
  final String? contentHtml;
  final String contentText;
}

const _responseLimit = 5 * 1024 * 1024;
const _regexInputLimit = 64 * 1024;
const _defaultParseTimeout = Duration(seconds: 5);

/// All selectors, JSON parsing, untrusted regular expressions and sanitizing
/// run on a bounded, killable isolate. Future.timeout alone cannot interrupt a
/// catastrophic backtracking RegExp, so explicitly kill the worker on deadline.
Future<PluginListResult> parsePluginList(
  PluginManifest manifest,
  String response,
  Uri finalUrl, {
  DateTime? discoveredAt,
  Duration timeout = _defaultParseTimeout,
}) async {
  final result = await _parseInWorker(
    manifest,
    response,
    finalUrl,
    false,
    (discoveredAt ?? DateTime.now()).toUtc(),
    timeout,
  );
  return result as PluginListResult;
}

Future<PluginDetailResult> parsePluginDetail(
  PluginManifest manifest,
  String response,
  Uri finalUrl, {
  Duration timeout = _defaultParseTimeout,
}) async {
  final result = await _parseInWorker(
    manifest,
    response,
    finalUrl,
    true,
    DateTime.now().toUtc(),
    timeout,
  );
  return result as PluginDetailResult;
}

Future<Object> _parseInWorker(
  PluginManifest manifest,
  String response,
  Uri finalUrl,
  bool detail,
  DateTime discoveredAt,
  Duration timeout,
) async {
  if (!manifest.permits(finalUrl)) pluginError('response.url', '未声明的来源');
  if (utf8.encode(response).length > _responseLimit) {
    pluginError('response', '页面超过 5 MiB');
  }
  final port = ReceivePort();
  Isolate? worker;
  try {
    worker = await Isolate.spawn(
      _parseWorker,
      (
        port.sendPort,
        manifest.rawJson,
        response,
        finalUrl.toString(),
        detail,
        discoveredAt,
      ),
      onError: port.sendPort,
      errorsAreFatal: true,
    );
    final message = await port.first.timeout(timeout);
    if (message case (true, Object result)) return result;
    if (message case (false, String path, String reason)) {
      pluginError(path, reason);
    }
    pluginError('response', '解析失败');
  } on TimeoutException {
    pluginError('response', '解析超时，已中止');
  } finally {
    worker?.kill(priority: Isolate.immediate);
    port.close();
  }
}

void _parseWorker((SendPort, String, String, String, bool, DateTime) input) {
  final (port, rawManifest, response, rawUrl, detail, discoveredAt) = input;
  try {
    final manifest = PluginManifest.parse(rawManifest);
    final parser = _DocumentParser(
      manifest,
      response,
      Uri.parse(rawUrl),
      detail,
    );
    final result = detail ? parser.detail() : parser.list(discoveredAt);
    port.send((true, result));
  } on PluginFormatException catch (error) {
    // Only diagnostic paths/reasons, never response text or private parameters.
    final prefix = '${error.path}: ';
    final reason = error.message.startsWith(prefix)
        ? error.message.substring(prefix.length)
        : '规则失配';
    port.send((false, error.path, reason));
  } catch (_) {
    port.send((false, 'response', '格式错误或规则失配'));
  }
}

class _DocumentParser {
  _DocumentParser(
    this.manifest,
    String response,
    this.finalUrl,
    bool isDetail,
  ) {
    final chosen = isDetail ? manifest.detail : manifest.list;
    if (chosen == null) pluginError('detail', '未声明正文规则');
    endpoint = chosen;
    prefix = isDetail ? 'detail' : 'list';
    if (endpoint.format == 'json') {
      try {
        root = jsonDecode(response);
      } on FormatException {
        pluginError('response', '不是有效 JSON');
      }
    } else {
      root = html.parse(response);
    }
  }
  final PluginManifest manifest;
  final Uri finalUrl;
  late final PluginEndpoint endpoint;
  late final String prefix;
  late final Object? root;

  PluginListResult list(DateTime now) {
    final Iterable<Object?> rows;
    if (endpoint.format == 'html') {
      final matches = (root as dom.Document).querySelectorAll(endpoint.items!);
      if (matches.isEmpty) pluginError('list.items', '没有匹配元素，规则失配');
      rows = matches;
    } else {
      final result = readPluginJsonPath(
        root,
        endpoint.itemPathSteps!,
        'list.items',
        allowMissing: false,
      );
      if (endpoint.itemsMode == 'entries') {
        if (result is! Map<String, Object?>) {
          pluginError('list.items', 'entries 模式要求响应路径指向对象');
        }
        rows = result.entries.map(
          (entry) => <String, Object?>{'key': entry.key, 'value': entry.value},
        );
      } else {
        if (result is! List) pluginError('list.items', '响应路径必须指向数组');
        rows = result;
      }
    }
    final items = <ParsedItem>[];
    final seen = <String>{};
    final missing = <String>{};
    var skipped = 0, duplicates = 0, eligible = 0;
    for (final row in rows) {
      if (endpoint.itemsRequirePathSteps case final steps?) {
        final requirement = readPluginJsonPath(row, steps, 'list.itemsRequire');
        if (requirement == null ||
            (requirement is String && requirement.trim().isEmpty)) {
          skipped++;
          continue;
        }
        if (requirement is! String &&
            requirement is! bool &&
            requirement is! num) {
          pluginError('list.itemsRequire', '条件路径必须指向字符串、数字或布尔值');
        }
      }
      eligible++;
      // A scalar row is valid only if explicitly read using "$".
      final title = _field(row, 'title') as String?;
      final link = _field(row, 'link') as String?;
      final explicitGuid = _field(row, 'guid') as String?;
      final guid =
          explicitGuid ??
          (link == null ? null : Uri.parse(link).removeFragment().toString());
      if (title == null ||
          guid == null ||
          (manifest.detail?.request.url == '{{link}}' && link == null)) {
        skipped++;
        continue;
      }
      if (!seen.add(guid)) {
        duplicates++;
        continue;
      }
      final body = _body(row);
      final published = _field(row, 'publishedAt') as DateTime?;
      if (published == null) missing.add(guid);
      final type = _field(row, 'mediaType') as String?;
      items.add(
        ParsedItem(
          guid: guid,
          title: title,
          link: link,
          publishedAt: published ?? now,
          author: _field(row, 'author') as String?,
          summary: _field(row, 'summary') as String? ?? '',
          contentHtml: body.contentHtml,
          contentText: body.contentText,
          imageUrl: _field(row, 'imageUrl') as String?,
          mediaType: switch (type) {
            'audio' => ArticleMediaType.audio,
            'video' => ArticleMediaType.video,
            _ => ArticleMediaType.blog,
          },
          enclosureUrl: _field(row, 'enclosureUrl') as String?,
          enclosureMime: _field(row, 'enclosureMime') as String?,
          enclosureLength: _field(row, 'enclosureLength') as int?,
          durationSeconds: _field(row, 'durationSeconds') as int?,
        ),
      );
    }
    if (eligible > 0 && items.isEmpty) {
      pluginError('list.fields', '所有列表条目均无有效标题或身份');
    }
    return PluginListResult(
      feed: ParsedFeed(
        title: manifest.name,
        siteUrl: manifest.homepage ?? pluginOrigin(finalUrl),
        items: List.unmodifiable(items),
      ),
      skipped: skipped,
      duplicateCount: duplicates,
      missingPublishedAt: Set.unmodifiable(missing),
    );
  }

  PluginDetailResult detail() {
    final result = _body(root);
    if (result.contentHtml == null && result.contentText.isEmpty) {
      pluginError('detail.fields', '未匹配有效正文');
    }
    return result;
  }

  PluginDetailResult _body(Object? context) {
    final contentHtml = _field(context, 'contentHtml') as String?;
    final explicitText = _field(context, 'contentText') as String?;
    final text =
        explicitText ??
        (contentHtml == null
            ? ''
            : (html.parseFragment(contentHtml).text ?? '').trim());
    return PluginDetailResult(contentHtml: contentHtml, contentText: text);
  }

  Object? _field(Object? context, String field) {
    final rules = endpoint.fields[field];
    if (rules == null) return null;
    for (final (i, rule) in rules.indexed) {
      final path = '$prefix.fields.$field${rules.length == 1 ? '' : '[$i]'}';
      String? value;
      if (rule.value != null) {
        value = rule.value;
      } else if (endpoint.format == 'html') {
        final dom.Element? match;
        if (rule.selector == ':scope') {
          match = context is dom.Document
              ? context.documentElement
              : context as dom.Element?;
        } else {
          match = context is dom.Document
              ? context.querySelector(rule.selector!)
              : (context as dom.Element).querySelector(rule.selector!);
        }
        if (match != null) {
          final selected = rule.remove.isEmpty ? match : match.clone(true);
          for (final selector in rule.remove) {
            for (final node in selected.querySelectorAll(selector).toList()) {
              node.remove();
            }
          }
          value = switch (rule.attr) {
            'text' => selected.text,
            'html' => selected.innerHtml,
            _ => selected.attributes[rule.attr],
          };
        }
      } else {
        final raw = readPluginJsonPath(context, rule.pathSteps!, path);
        if (raw is String) {
          value = raw;
        } else if (raw is bool || raw is num) {
          value = jsonEncode(raw);
        } else if (raw != null) {
          pluginError(path, '字段不是字符串、数字或布尔值');
        }
      }
      value = value?.trim();
      if (value == null || value.isEmpty) continue;
      if (rule.pattern != null) {
        if (value.length > _regexInputLimit) pluginError(path, '正则输入超过限制');
        final match = RegExp(rule.pattern!).firstMatch(value);
        if (match == null) continue;
        value = match.group(rule.group)?.trim();
        if (value == null || value.isEmpty) continue;
      }
      final converted = _convert(field, value, rule.unit, rule.urlTemplate);
      if (converted != null) return converted;
    }
    return null;
  }

  Object? _convert(
    String field,
    String value,
    String? unit,
    String? urlTemplate,
  ) {
    switch (field) {
      case 'publishedAt':
        return _parseDate(value, unit);
      case 'link':
      case 'imageUrl':
      case 'enclosureUrl':
        if (urlTemplate != null) {
          try {
            return expandPluginFieldUrl(
              manifest,
              urlTemplate,
              value,
            ).toString();
          } on FormatException {
            // Invalid dynamic value permits the next declared fallback rule.
            return null;
          }
        }
        return _scopedUrl(value, finalUrl, manifest.permits)?.toString();
      case 'mediaType':
        return const {'blog', 'audio', 'video'}.contains(value) ? value : null;
      case 'enclosureLength':
      case 'durationSeconds':
        if (!RegExp(r'^[0-9]+$').hasMatch(value)) return null;
        final i = int.tryParse(value);
        return i != null && i >= 0 ? i : null;
      case 'contentHtml':
        final cleaned = sanitizePluginHtml(manifest, value, finalUrl).trim();
        // Stripped scripts/forms/surfaces cannot count as a cached body.
        if (cleaned.isEmpty ||
            (html.parseFragment(cleaned).text ?? '').trim().isEmpty) {
          return null;
        }
        return cleaned;
      default:
        // Plain text fields remain plain text, even if the source contains
        // markup-looking characters: never interpret as HTML in these fields.
        final text = value
            .replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]'), '')
            .trim();
        return text.isEmpty ? null : text;
    }
  }
}

DateTime? _parseDate(String value, String? unit) {
  if (unit != null) {
    if (!RegExp(r'^-?[0-9]+$').hasMatch(value)) return null;
    final integer = BigInt.tryParse(value);
    if (integer == null) return null;
    final ms = unit == 's' ? integer * BigInt.from(1000) : integer;
    if (ms.abs() > BigInt.from(8640000000000000)) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true);
  }
  final match = RegExp(
    r'^([+-]?\d{4,6})-?(\d{2})-?(\d{2})[Tt ](\d{2}):?(\d{2})(?::?(\d{2})(?:[.,]\d+)?)?([Zz]|[+-](\d{2})(?::?(\d{2}))?)$',
  ).firstMatch(value);
  if (match == null) return null;
  final year = int.parse(match[1]!),
      month = int.parse(match[2]!),
      day = int.parse(match[3]!);
  final hour = int.parse(match[4]!), minute = int.parse(match[5]!);
  final second = int.tryParse(match[6] ?? '0') ?? 0;
  final zoneHour = int.tryParse(match[8] ?? '0') ?? 0;
  final zoneMinute = int.tryParse(match[9] ?? '0') ?? 0;
  if (month < 1 ||
      month > 12 ||
      day < 1 ||
      hour > 23 ||
      minute > 59 ||
      second > 59 ||
      zoneHour > 23 ||
      zoneMinute > 59) {
    return null;
  }
  try {
    if (day > DateTime.utc(year, month + 1, 0).day) return null;
    return DateTime.tryParse(value)?.toUtc();
  } catch (_) {
    return null;
  }
}

Uri? _scopedUrl(String value, Uri? base, bool Function(Uri) permitted) {
  if (RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(value)) return null;
  final ref = Uri.tryParse(value);
  if (ref == null) return null;
  final url = base?.resolveUri(ref) ?? ref;
  return permitted(url) ? url : null;
}

const _safeTags = {
  'a',
  'abbr',
  'article',
  'aside',
  'b',
  'bdi',
  'bdo',
  'blockquote',
  'br',
  'caption',
  'cite',
  'code',
  'col',
  'colgroup',
  'dd',
  'del',
  'details',
  'dfn',
  'div',
  'dl',
  'dt',
  'em',
  'figcaption',
  'figure',
  'footer',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'hr',
  'i',
  'ins',
  'kbd',
  'li',
  'main',
  'mark',
  'ol',
  'p',
  'pre',
  'q',
  'rp',
  'rt',
  'ruby',
  's',
  'samp',
  'section',
  'small',
  'span',
  'strong',
  'sub',
  'summary',
  'sup',
  'table',
  'tbody',
  'td',
  'tfoot',
  'th',
  'thead',
  'time',
  'tr',
  'u',
  'ul',
  'var',
};
const _dropTags = {
  'script',
  'style',
  'noscript',
  'template',
  'form',
  'input',
  'button',
  'select',
  'option',
  'textarea',
  'iframe',
  'frame',
  'frameset',
  'object',
  'embed',
  'svg',
  'math',
  'canvas',
  'link',
  'base',
  'meta',
  'head',
  'audio',
  'video',
  'source',
  'track',
  'portal',
  'applet',
};

/// Only canonical image URLs survive. The renderer uses PluginTransport.
String sanitizePluginHtml(PluginManifest manifest, String raw, Uri finalUrl) {
  if (!manifest.permits(finalUrl)) return '';
  return _sanitize(
    raw,
    (value) => _scopedUrl(value, finalUrl, manifest.permits),
  );
}

/// Sanitize imported HTML again before routing images through the current manifest.
String sanitizePluginHtmlForDisplay(String raw) =>
    _sanitize(raw, (value) => _scopedUrl(value, null, isPluginHttpsUri));

String _sanitize(String raw, Uri? Function(String) resolveUrl) {
  if (raw.length > _responseLimit) return '';
  final root = html.parseFragment(raw);
  for (final element in root.querySelectorAll('*').toList()) {
    final tag = element.localName;
    if (tag == 'img') {
      final src = element.attributes['src'];
      final url = src == null ? null : resolveUrl(src);
      final alt = element.attributes['alt']?.trim() ?? '';
      if (url != null) {
        element.attributes
          ..clear()
          ..['src'] = url.toString()
          ..['alt'] = alt;
      } else if (alt.isNotEmpty) {
        element.replaceWith(dom.Element.tag('span')..text = alt);
      } else {
        element.remove();
      }
      continue;
    }
    if (_dropTags.contains(tag) ||
        element.namespaceUri != 'http://www.w3.org/1999/xhtml') {
      element.remove();
      continue;
    }
    if (!_safeTags.contains(tag)) {
      final parent = element.parentNode;
      if (parent != null) {
        for (final child in element.nodes.toList()) {
          parent.insertBefore(child, element);
        }
      }
      element.remove();
      continue;
    }
    final href = tag == 'a' ? element.attributes['href'] : null;
    final title = element.attributes['title'];
    final colspan = int.tryParse(element.attributes['colspan'] ?? '');
    final rowspan = int.tryParse(element.attributes['rowspan'] ?? '');
    element.attributes.clear();
    final url = href == null ? null : resolveUrl(href);
    if (url != null) element.attributes['href'] = url.toString();
    if (title != null && title.length <= 1024) {
      element.attributes['title'] = title;
    }
    if (tag == 'td' || tag == 'th') {
      if (colspan != null && colspan >= 1 && colspan <= 20) {
        element.attributes['colspan'] = '$colspan';
      }
      if (rowspan != null && rowspan >= 1 && rowspan <= 20) {
        element.attributes['rowspan'] = '$rowspan';
      }
    }
  }
  return root.outerHtml;
}
