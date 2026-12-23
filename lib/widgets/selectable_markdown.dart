import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

/// Markdown text with the same native selection behavior as article text.
///
/// Remote images are intentionally disabled. Comments and model responses are
/// untrusted text, so rendering their Markdown must not create an image
/// loading side channel or unexpected network traffic.
class SelectableMarkdown extends StatelessWidget {
  const SelectableMarkdown({
    super.key,
    required this.data,
    this.style,
    this.linkColor,
    this.onTapLink,
  });

  final String data;
  final TextStyle? style;
  final Color? linkColor;
  final MarkdownTapLinkCallback? onTapLink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = style ?? theme.textTheme.bodyMedium;
    final link = linkColor ?? theme.colorScheme.primary;
    final sheet = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: base,
      a: base?.copyWith(
        color: link,
        decoration: TextDecoration.underline,
        decorationColor: link.withValues(alpha: 0.45),
      ),
      strong: base?.copyWith(fontWeight: FontWeight.w700),
      em: base?.copyWith(fontStyle: FontStyle.italic),
      blockquote: base?.copyWith(
        color: theme.textTheme.bodyMedium?.color?.withValues(alpha: 0.78),
        fontStyle: FontStyle.italic,
      ),
      blockquoteDecoration: BoxDecoration(
        border: Border(left: BorderSide(color: theme.dividerColor, width: 2)),
      ),
      blockquotePadding: const EdgeInsets.only(left: 12),
      code: base?.copyWith(
        fontFamily: 'monospace',
        fontSize: (base.fontSize ?? 14) * .92,
      ),
      codeblockDecoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      codeblockPadding: const EdgeInsets.all(10),
      listBullet: base,
      h1: base?.copyWith(fontSize: (base.fontSize ?? 14) * 1.35),
      h2: base?.copyWith(fontSize: (base.fontSize ?? 14) * 1.2),
      h3: base?.copyWith(fontSize: (base.fontSize ?? 14) * 1.1),
    );

    return MarkdownBody(
      data: data,
      selectable: true,
      shrinkWrap: true,
      styleSheet: sheet,
      onTapLink: onTapLink,
      // Markdown images are deliberately not rendered for untrusted text.
      sizedImageBuilder: (_) => const SizedBox.shrink(),
    );
  }
}
