/// Decodes common named and numeric HTML entities (e.g. `&#8217;`, `&#x2019;`,
/// `&mdash;`, `&nbsp;`) for plain-text titles, summaries, and excerpts.
String decodeHtmlEntities(String input) {
  if (!input.contains('&')) return input;

  var out = input
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&mdash;', '—')
      .replaceAll('&ndash;', '–')
      .replaceAll('&hellip;', '…')
      .replaceAll('&lsquo;', '‘')
      .replaceAll('&rsquo;', '’')
      .replaceAll('&ldquo;', '“')
      .replaceAll('&rdquo;', '”')
      .replaceAll('&middot;', '·')
      .replaceAll('&bull;', '•')
      .replaceAll('&copy;', '©')
      .replaceAll('&reg;', '®')
      .replaceAll('&trade;', '™')
      .replaceAll('&times;', '×')
      .replaceAll('&laquo;', '«')
      .replaceAll('&raquo;', '»');

  out = out.replaceAllMapped(_numericEntityRe, (match) {
    final hex = match.group(1);
    final dec = match.group(2);
    final codePoint = hex != null
        ? int.tryParse(hex, radix: 16)
        : (dec != null ? int.tryParse(dec) : null);
    if (codePoint == null || codePoint <= 0 || codePoint > 0x10FFFF) {
      return match.group(0)!;
    }
    if (codePoint == 0xA0) return ' ';
    return String.fromCharCode(codePoint);
  });

  // Decode `&amp;` last so double-encoded entities don't get mangled earlier,
  // then run one final numeric pass for feeds that double-encode `&#8217;`.
  if (out.contains('&amp;')) {
    out = out.replaceAll('&amp;', '&');
    if (out.contains('&#')) {
      out = out.replaceAllMapped(_numericEntityRe, (match) {
        final hex = match.group(1);
        final dec = match.group(2);
        final codePoint = hex != null
            ? int.tryParse(hex, radix: 16)
            : (dec != null ? int.tryParse(dec) : null);
        if (codePoint == null || codePoint <= 0 || codePoint > 0x10FFFF) {
          return match.group(0)!;
        }
        if (codePoint == 0xA0) return ' ';
        return String.fromCharCode(codePoint);
      });
    }
  }

  return out;
}

final _numericEntityRe = RegExp(
  r'&#(?:x([0-9a-fA-F]+)|([0-9]+));',
);
