import 'dart:convert';
import 'package:html/dom.dart';
import 'package:html/parser.dart';

enum ReadingMode { original, bilingual, translated }

const languages = {
  'en': '英语',
  'zh': '中文',
  'ja': '日语',
  'ko': '韩语',
  'fr': '法语',
  'de': '德语',
  'es': '西班牙语',
};
const tones = ['自然', '专业', '口语', '直译', '文学'];

/// Conservative offline check. Uncertain language never starts a paid request.
String? detectLanguage(String body) {
  final sample = body.replaceAll(RegExp(r'https?://\S+'), ' ').toLowerCase();
  int count(String pattern) =>
      RegExp(pattern, unicode: true).allMatches(sample).length;
  final n = count(r'\p{L}');
  if (n < 12) return null;
  final kana = count(r'[\u3040-\u30ff]');
  final han = count(r'[\u3400-\u9fff]');
  if (kana >= 3 && (kana + han) / n > .6) return 'ja';
  if (count(r'[가-힣]') / n > .6) return 'ko';
  if (kana == 0 && han / n > .65) return 'zh';
  if (count('[a-z]') / n < .8) return null;
  final words = RegExp(
    r'\p{L}+',
    unicode: true,
  ).allMatches(sample).map((m) => m[0]!).toSet();
  const cues = {
    'en':
        'the a an and of to in is are was were with for from this that it as on by we you has have be not will can how what about your our',
    'fr':
        'le la les des une un du dans est pour avec au aux que sur et ce qui cette pas vous',
    'de':
        'der die das und ist ein eine zu in den mit von für des auf im dem nicht sich werden',
    'es':
        'el la los las una un de del es que en para con por se como más esta sus su al',
  };
  final scores =
      cues.entries
          .map((e) => (e.key, e.value.split(' ').where(words.contains).length))
          .toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
  return scores.first.$2 >= 2 && scores.first.$2 > scores[1].$2 + 1
      ? scores.first.$1
      : null;
}

class TranslationDocument {
  TranslationDocument(String html) : _root = parseFragment(html) {
    _scan(_root);
  }
  factory TranslationDocument.plain(String text) => TranslationDocument(
    text
        .split(RegExp(r'[\r\n]+'))
        .map((s) => '<p>${htmlEscape.convert(s)}</p>')
        .join(),
  );
  final DocumentFragment _root;
  final _runs = <_Paragraph>[];
  Iterable<String> get segments => _runs.map((r) => r.source);
  String get languageSample => _runs.map((r) => r.plain).join(' ');
  static const _skip = {
    'pre',
    'code',
    'kbd',
    'samp',
    'script',
    'noscript',
    'style',
    'svg',
    'math',
    'textarea',
    'iframe',
    'video',
    'audio',
    'button',
    'template',
    'rt',
  };
  static const _blocks = {
    'article',
    'aside',
    'blockquote',
    'div',
    'section',
    'main',
    'header',
    'footer',
    'figure',
    'figcaption',
    'li',
    'ol',
    'ul',
    'dl',
    'dt',
    'dd',
    'p',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'table',
    'tbody',
    'thead',
    'tr',
    'th',
    'td',
    'caption',
    'address',
    'summary',
    'details',
    'nav',
    'body',
    'center',
  };
  static final _letter = RegExp(r'\p{L}', unicode: true);

  static bool _protected(Element node) =>
      _skip.contains(node.localName) ||
      node.attributes.containsKey('hidden') ||
      node.attributes['translate'] == 'no' ||
      node.classes.contains('notranslate');

  // Inline siblings form one translation unit. Keep block and line boundaries.
  void _scan(Node block) {
    var nodes = <Node>[];
    void flush() {
      if (nodes.isEmpty) return;
      final meaningful = nodes
          .where((n) => n is! Text || n.data.trim().isNotEmpty)
          .toList();
      // A whole paragraph wrapped in one link/span needs no model markup.
      final only = meaningful.length == 1 ? meaningful.first : null;
      if (only is Element &&
          !_protected(only) &&
          only.nodes.isNotEmpty &&
          only.querySelector('img,svg') == null &&
          only.nodes.every((n) => n is Text)) {
        final paragraph = _Paragraph(only.nodes.toList(), anchor: only);
        if (_letter.hasMatch(paragraph.plain)) _runs.add(paragraph);
      } else {
        final paragraph = _Paragraph(nodes);
        if (_letter.hasMatch(paragraph.plain)) _runs.add(paragraph);
      }
      nodes = [];
    }

    for (final node in block.nodes) {
      if (node is Element &&
          (_blocks.contains(node.localName) ||
              const {
                'br',
                'hr',
                'pre',
                'script',
                'style',
                'video',
                'audio',
                'iframe',
              }.contains(node.localName) ||
              node.querySelector('br, p, div, li, blockquote') != null)) {
        flush();
        if (!_protected(node)) _scan(node);
      } else {
        nodes.add(node);
      }
    }
    flush();
  }

  String render(Map<String, String> translations, ReadingMode mode) {
    if (mode == ReadingMode.original) return _root.outerHtml;
    final copy = TranslationDocument._copy(_root.clone(true));
    for (final run in copy._runs) {
      final result = translations[run.source];
      if (result == null) continue;
      run.insert(result, mode);
    }
    return copy._root.outerHtml;
  }

  TranslationDocument._copy(this._root) {
    _scan(_root);
  }
}

final inlineMarker = RegExp(r'⟦(/?)(\d+)(/?)⟧');

/// Only source DOM nodes may supply tags and attributes. Markers may move
/// with word order, but must stay balanced and keep their original parent.
bool validInlineMarkers(String source, String result) {
  if (!source.contains('⟦') && !result.contains('⟦')) return true;
  final expected = inlineMarker.allMatches(source).map((m) => m[0]!).toList();
  final actual = inlineMarker.allMatches(result).map((m) => m[0]!).toList();
  if (expected.length != actual.length) return false;
  if (expected.join() == actual.join()) return true;
  Map<String, String>? parents(List<String> tokens) {
    final stack = <String>[];
    final tree = <String, String>{};
    for (final token in tokens) {
      final match = inlineMarker.firstMatch(token)!;
      if (match[1] == '/') {
        if (stack.isEmpty || stack.removeLast() != '⟦${match[2]}⟧') return null;
      } else {
        if (tree.containsKey(token)) return null;
        tree[token] = stack.lastOrNull ?? '';
        if (match[3] != '/') stack.add(token);
      }
    }
    return stack.isEmpty ? tree : null;
  }

  final a = parents(expected), b = parents(actual);
  return a != null &&
      b != null &&
      a.length == b.length &&
      a.keys.every((k) => a[k] == b[k]);
}

class _Paragraph {
  final Node? anchor;
  _Paragraph(this.nodes, {this.anchor}) {
    source = nodes.map(_encode).join().trim();
    plain = source.replaceAll(inlineMarker, ' ');
  }
  final List<Node> nodes;
  final _elements = <Node>[];
  late final String source, plain;
  String _encode(Node node) {
    if (node is Text &&
        !RegExp(r'^https?://\S+$').hasMatch(node.data.trim()) &&
        !inlineMarker.hasMatch(node.data)) {
      return node.data;
    }
    final id = _elements.length;
    _elements.add(node);
    if (node is! Element ||
        TranslationDocument._protected(node) ||
        node.nodes.isEmpty) {
      return '⟦$id/⟧';
    }
    return '⟦$id⟧${node.nodes.map(_encode).join()}⟦/$id⟧';
  }

  void insert(String value, ReadingMode mode) {
    if (!validInlineMarkers(source, value)) return;
    final fragment = DocumentFragment();
    Node current = fragment;
    var start = 0;
    for (final marker in inlineMarker.allMatches(value)) {
      if (marker.start > start) {
        current.append(Text(value.substring(start, marker.start)));
      }
      start = marker.end;
      if (marker[1] == '/') {
        current = current.parentNode!;
      } else {
        final opaque = marker[3] == '/';
        final node = _elements[int.parse(marker[2]!)].clone(opaque);
        if (mode == ReadingMode.bilingual &&
            opaque &&
            node is Element &&
            (node.attributes.containsKey('hidden') ||
                const {
                  'script',
                  'style',
                  'template',
                  'noscript',
                }.contains(node.localName))) {
          continue;
        }
        current.append(node);
        if (!opaque) current = node;
      }
    }
    if (start < value.length) current.append(Text(value.substring(start)));
    final parent = nodes.first.parentNode!;
    if (mode == ReadingMode.translated) {
      for (final node in fragment.nodes.toList()) {
        parent.insertBefore(node, nodes.first);
      }
      for (final node in nodes) {
        node.remove();
      }
    } else {
      final span = Element.tag('span')
        ..classes.add('wepseed-translation')
        ..text = fragment.text;
      final end = anchor ?? nodes.last;
      final container = end.parentNode;
      final anchorNode =
          container is Element &&
              const {'h1', 'h2', 'h3'}.contains(container.localName)
          ? container
          : end;
      final siblings = anchorNode.parentNode!.nodes;
      siblings.insert(siblings.indexOf(anchorNode) + 1, span);
    }
  }
}
