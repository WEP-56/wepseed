import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/html_entities.dart';
import '../../core/utils/open_url.dart';
import '../../data/models/models.dart';
import '../../data/plugins/parser.dart';
import '../../widgets/app_network_image.dart';
import '../../widgets/image_viewer.dart';
import 'article_toc.dart';

String articleHtml(Article article) => article.source.kind == 'plugin'
    ? sanitizePluginHtmlForDisplay(article.contentHtml!)
    : sanitizeArticleHtml(article.contentHtml!);

/// Renders article body: HTML when available, else plain text.
///
/// When [tocEntries] is non-empty, headings h1–h3 are keyed for [EdgeScrubber].
class ArticleBody extends StatelessWidget {
  const ArticleBody({
    super.key,
    required this.article,
    this.tocEntries = const [],
    this.translatedHtml,
  });

  final Article article;
  final String? translatedHtml;
  final List<ScrubEntry> tocEntries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Dark mode: keep body near-white; avoid mid-grey that vanishes on #0A0A0A.
    final textColor = isDark
        ? const Color(0xFFF0F0F0)
        : AppColors.textPrimaryLight;
    final secondary = isDark
        ? const Color(0xFFC4C4C4)
        : AppColors.textSecondaryLight;
    final muted = isDark
        ? const Color(0xFF9A9A9A)
        : AppColors.textTertiaryLight;
    final linkColor = isDark
        ? const Color(0xFF7CB8F0)
        : const Color(0xFF2563EB);

    if (article.hasHtmlBody || translatedHtml != null) {
      final isPlugin = article.source.kind == 'plugin';
      var html = translatedHtml ?? articleHtml(article);
      if (tocEntries.isNotEmpty) {
        html = injectTocMarkers(html, tocEntries.length);
      }

      return SelectionArea(
        child: Html(
          data: html,
          onLinkTap: (url, _, _) {
            openUrl(
              url,
              context: context,
              mode: isPlugin ? UrlOpenMode.system : UrlOpenMode.inApp,
            );
          },
          extensions: [
            TagExtension(
              tagsToExtend: const {'img'},
              builder: (ctx) {
                final src = ctx.attributes['src'];
                if (src == null || src.isEmpty) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // 全屏看图沿用同一条受控加载链路：插件源走
                    // AppNetworkImage 的守卫加载，普通源走缓存网络图。
                    onTap: () => showImageViewer(
                      context,
                      url: src,
                      source: article.source,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: isPlugin
                          ? AppNetworkImage(
                              url: src,
                              source: article.source,
                              fit: BoxFit.contain,
                              width: double.infinity,
                            )
                          : CachedNetworkImage(
                              imageUrl: src,
                              fit: BoxFit.contain,
                              width: double.infinity,
                              placeholder: (_, _) => Container(
                                height: 160,
                                color: isDark
                                    ? AppColors.inkSoft
                                    : AppColors.wash,
                              ),
                              errorWidget: (_, _, _) => Container(
                                height: 80,
                                alignment: Alignment.center,
                                color: isDark
                                    ? AppColors.inkSoft
                                    : AppColors.wash,
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  color: muted,
                                ),
                              ),
                            ),
                    ),
                  ),
                );
              },
            ),
            if (tocEntries.isNotEmpty)
              TagExtension(
                tagsToExtend: const {'h1', 'h2', 'h3'},
                builder: (ctx) {
                  final idx = int.tryParse(ctx.attributes['data-toc'] ?? '');
                  final tag = ctx.elementName.toLowerCase();
                  final level = switch (tag) {
                    'h1' => 1,
                    'h3' => 3,
                    _ => 2,
                  };
                  final style = switch (level) {
                    1 => theme.textTheme.headlineSmall?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                      color: textColor,
                    ),
                    3 => theme.textTheme.titleMedium?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                      color: textColor,
                    ),
                    _ => theme.textTheme.titleLarge?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      height: 1.32,
                      color: textColor,
                    ),
                  };
                  final title =
                      idx != null && idx >= 0 && idx < tocEntries.length
                      ? tocEntries[idx].label
                      : _plain(ctx.innerHtml);
                  final key = idx != null && idx >= 0 && idx < tocEntries.length
                      ? tocEntries[idx].key
                      : null;

                  return Padding(
                    key: key,
                    padding: EdgeInsets.only(
                      top: level == 1 ? 26 : (level == 2 ? 22 : 16),
                      bottom: level == 3 ? 8 : 10,
                    ),
                    child: Text(
                      translatedHtml == null
                          ? decodeHtmlEntities(title)
                          : ctx.element?.text ?? title,
                      style: style,
                    ),
                  );
                },
              ),
          ],
          style: {
            // Wildcard forces contrast even when feed injects grey inline styles
            // (sanitize strips many; this is the safety net).
            '*': Style(color: textColor),
            'body': Style(
              margin: Margins.zero,
              padding: HtmlPaddings.zero,
              fontSize: FontSize(16.5),
              lineHeight: const LineHeight(1.88),
              letterSpacing: 0.05,
              color: textColor,
              fontFamily: theme.textTheme.bodyLarge?.fontFamily,
            ),
            'p': Style(margin: Margins.only(bottom: 18), color: textColor),
            'div': Style(color: textColor),
            'span': Style(color: textColor),
            if (translatedHtml != null)
              '.wepseed-translation': Style(
                display: Display.block,
                margin: Margins.only(top: 7, bottom: 6),
                padding: HtmlPaddings.only(left: 12, top: 2, bottom: 2),
                border: Border(
                  left: BorderSide(
                    width: 2,
                    color: isDark
                        ? const Color(0xFF82735D)
                        : const Color(0xFFD3BFA0),
                  ),
                ),
                color: isDark
                    ? const Color(0xFFD6CBB8)
                    : const Color(0xFF705C43),
                fontSize: FontSize(15.5),
                lineHeight: const LineHeight(1.75),
              ),
            'h1': Style(
              fontSize: FontSize(22),
              fontWeight: FontWeight.w700,
              margin: Margins.only(top: 26, bottom: 12),
              color: textColor,
            ),
            'h2': Style(
              fontSize: FontSize(19),
              fontWeight: FontWeight.w700,
              margin: Margins.only(top: 22, bottom: 10),
              color: textColor,
            ),
            'h3': Style(
              fontSize: FontSize(17),
              fontWeight: FontWeight.w600,
              margin: Margins.only(top: 16, bottom: 8),
              color: textColor,
            ),
            'h4': Style(
              fontSize: FontSize(16),
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
            'a': Style(
              color: linkColor,
              textDecoration: TextDecoration.underline,
              textDecorationColor: linkColor.withValues(alpha: 0.45),
            ),
            'blockquote': Style(
              margin: Margins.symmetric(vertical: 18),
              padding: HtmlPaddings.only(left: 14),
              border: Border(
                left: BorderSide(
                  color: isDark ? AppColors.borderDark : AppColors.borderLight,
                  width: 2,
                ),
              ),
              color: secondary,
              fontStyle: FontStyle.italic,
            ),
            'pre': Style(
              backgroundColor: isDark ? AppColors.inkCard : AppColors.wash,
              padding: HtmlPaddings.all(12),
              margin: Margins.symmetric(vertical: 10),
              fontSize: FontSize(13.5),
              whiteSpace: WhiteSpace.pre,
              color: textColor,
            ),
            'code': Style(
              backgroundColor: isDark ? AppColors.inkCard : AppColors.wash,
              fontSize: FontSize(14),
              fontFamily: 'monospace',
              color: textColor,
            ),
            'ul': Style(
              margin: Margins.only(bottom: 12, left: 4),
              color: textColor,
            ),
            'ol': Style(
              margin: Margins.only(bottom: 12, left: 4),
              color: textColor,
            ),
            'li': Style(
              margin: Margins.only(bottom: 8),
              color: textColor,
              listStylePosition: ListStylePosition.outside,
            ),
            'strong': Style(color: textColor, fontWeight: FontWeight.w700),
            'b': Style(color: textColor, fontWeight: FontWeight.w700),
            'em': Style(color: textColor),
            'i': Style(color: textColor),
            'img': Style(
              width: Width(100, Unit.percent),
              margin: Margins.symmetric(vertical: 8),
            ),
            'figure': Style(margin: Margins.symmetric(vertical: 12)),
            'figcaption': Style(
              fontSize: FontSize(12.5),
              color: muted,
              textAlign: TextAlign.center,
              margin: Margins.only(top: 6),
            ),
            'hr': Style(
              margin: Margins.symmetric(vertical: 16),
              border: Border(
                top: BorderSide(
                  color: isDark
                      ? AppColors.dividerDark
                      : AppColors.dividerLight,
                ),
              ),
            ),
            'table': Style(color: textColor),
            'td': Style(color: textColor, padding: HtmlPaddings.all(4)),
            'th': Style(
              color: textColor,
              fontWeight: FontWeight.w600,
              padding: HtmlPaddings.all(4),
            ),
          },
        ),
      );
    }

    final plain = article.body.trim().isEmpty
        ? article.summary.trim()
        : article.body.trim();
    if (plain.isEmpty) {
      return Text(
        '暂无正文。可打开原文阅读。',
        style: theme.textTheme.bodyLarge?.copyWith(
          color: secondary,
          height: 1.55,
        ),
      );
    }

    return SelectableText(
      decodeHtmlEntities(plain),
      style: theme.textTheme.bodyLarge?.copyWith(
        height: 1.88,
        fontSize: 16.5,
        letterSpacing: 0.05,
        color: textColor,
      ),
    );
  }

  static String _plain(String html) {
    return html
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

/// Strip feed-provided greys / opacity that kill dark-mode contrast.
String sanitizeArticleHtml(String raw) {
  var s = raw.trim();
  // color: … in style attributes
  s = s.replaceAll(
    RegExp(r'''color\s*:\s*[^;"']+;?''', caseSensitive: false),
    '',
  );
  // opacity that fades body
  s = s.replaceAll(
    RegExp(r'''opacity\s*:\s*[^;"']+;?''', caseSensitive: false),
    '',
  );
  // legacy <font color="…">
  s = s.replaceAll(
    RegExp(r'''\scolor\s*=\s*["'][^"']*["']''', caseSensitive: false),
    '',
  );
  // empty style=""
  s = s.replaceAll(
    RegExp(r'''\sstyle\s*=\s*["']\s*["']''', caseSensitive: false),
    '',
  );
  return s;
}
