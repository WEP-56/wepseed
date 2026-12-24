import 'package:flutter/material.dart';
import '../../core/utils/html_entities.dart';
import '../../data/db/app_database.dart';
import '../../data/llm/llm_client.dart';
import '../../data/models/models.dart';
import '../../data/translation/document.dart';
import '../../data/translation/translator.dart';
import 'article_body.dart';

class ReadingTranslation {
  ReadingTranslation(this.article, this.prefs, this.translator, this.refresh) {
    if (prefs.automatic && prefs.model != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed &&
            _generation == 0 &&
            detectLanguage(document.languageSample) == prefs.source) {
          cycle();
        }
      });
    }
  }
  final Article article;
  final TranslationPreference prefs;
  final ArticleTranslator translator;
  final VoidCallback refresh;
  late final document = article.hasHtmlBody
      ? TranslationDocument(articleHtml(article))
      : TranslationDocument.plain(
          decodeHtmlEntities(
            article.body.trim().isEmpty
                ? article.summary.trim()
                : article.body.trim(),
          ),
        );
  bool matches(Article a, TranslationPreference p) =>
      p == prefs &&
      article.id == a.id &&
      article.title == a.title &&
      article.summary == a.summary &&
      article.contentHtml == a.contentHtml &&
      article.body == a.body;
  var mode = ReadingMode.original;
  var _generation = 0;
  bool _disposed = false;
  String? progress, error;
  Map<String, String>? _map;
  final _html = <ReadingMode, String>{};
  String? get html => mode == ReadingMode.original || _map == null
      ? null
      : _html.putIfAbsent(mode, () => document.render(_map!, mode));
  String display(String text) {
    final translation = _map?[text.trim()];
    if (translation == null || mode == ReadingMode.original) return text;
    return mode == ReadingMode.bilingual ? '$text\n$translation' : translation;
  }

  IconData get icon => switch (mode) {
    ReadingMode.original => Icons.translate_rounded,
    ReadingMode.bilingual => Icons.view_agenda_outlined,
    ReadingMode.translated => Icons.g_translate_rounded,
  };
  String get tooltip => switch (mode) {
    ReadingMode.original => '原文 · 切换至双语对照',
    ReadingMode.bilingual => '双语对照 · 仅看译文',
    ReadingMode.translated => '译文 · 返回原文',
  };
  void dispose() {
    _disposed = true;
    _generation++;
  }

  bool _complete = false;
  double? fraction;
  void stop() {
    _generation++;
    progress = null;
    fraction = null;
    error = '翻译已停止';
    refresh();
  }

  Future<void> cycle() async {
    mode = ReadingMode.values[(mode.index + 1) % ReadingMode.values.length];
    if (mode == ReadingMode.original) {
      _generation++;
      progress = error = null;
      fraction = null;
    }
    if (mode == ReadingMode.bilingual && !_complete && progress == null) {
      await start();
    } else {
      refresh();
    }
  }

  Future<void> start() async {
    if (progress != null || _disposed) return;
    final generation = ++_generation;
    bool cancelled() => _disposed || generation != _generation;
    if (mode == ReadingMode.original) mode = ReadingMode.bilingual;
    error = null;
    progress = '正在翻译…';
    refresh();
    try {
      final texts = [
        decodeHtmlEntities(article.title).trim(),
        if (article.showSummaryAsLead)
          decodeHtmlEntities(article.summary).trim(),
        ...document.segments,
      ]..removeWhere((s) => s.isEmpty);
      if (texts.isEmpty) throw LlmException('没有可翻译的文字');
      await translator.translate(
        texts,
        prefs,
        cancelled: cancelled,
        progress: (ready, done, total) {
          if (cancelled()) return;
          if (ready.isNotEmpty && ready.length != _map?.length) {
            _map = ready;
            _html.clear();
          }
          fraction = total > 0 ? done / total : null;
          progress = total > 1 ? '翻译中 · 已完成 $done / $total 批' : '正在翻译…';
          refresh();
        },
      );
      if (cancelled()) return;
      _complete = true;
    } catch (e) {
      if (cancelled()) return;
      if (_map == null) mode = ReadingMode.original;
      error = e is LlmException ? e.message : '翻译失败，请稍后重试';
    }
    progress = null;
    fraction = null;
    refresh();
  }
}
