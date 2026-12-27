import type { Source } from '@/data/types';

const escape = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;');

export function downloadOpml(sources: Source[]) {
  const lines = sources.map((s) => {
    const url = s.id.startsWith('http') ? s.id : s.domain.includes('.') ? `https://${s.domain}/feed` : '';
    return `    <outline type="rss" text="${escape(s.name)}"${url ? ` xmlUrl="${escape(url)}"` : ''}/>`;
  });
  const xml = `<?xml version="1.0" encoding="UTF-8"?>\n<opml version="2.0">\n  <head>\n    <title>WEPSEED</title>\n  </head>\n  <body>\n${lines.join('\n')}\n  </body>\n</opml>\n`;
  const link = document.createElement('a');
  link.href = URL.createObjectURL(new Blob([xml], { type: 'text/x-opml' }));
  link.download = 'wepseed.opml';
  link.click();
  window.setTimeout(() => URL.revokeObjectURL(link.href), 1000);
}
