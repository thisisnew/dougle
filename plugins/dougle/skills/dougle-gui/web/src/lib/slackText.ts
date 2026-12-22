import { esc, inline } from './markdown';

// ---- the text of an ask result sent to Slack ----------------------------------
// The preview is the exact text sent through the person's Slack connector, which takes standard Markdown; the
// sources list (with its [1] markers) can be left out.
const SOURCES_HEAD = /^\s*(?:#{1,6}\s*)?(?:\*\*|__)?\s*(출처|근거|참고 자료|Sources?|References?)\s*(?:\*\*|__)?\s*:?\s*$/i;
export function withoutSources(text: string): string {
  const lines = text.split('\n');
  const at = lines.findIndex(line => SOURCES_HEAD.test(line));
  const body = at === -1 ? lines : lines.slice(0, at);
  return body.join('\n').replace(/[ \t]?\[\d+(?:\s*[,–-]\s*\d+)*\](?!\()/g, '').replace(/\n{3,}/g, '\n\n').trim();
}

// Every message sent from the panel ends with the Dougle signature line, the answer as it is included.
export const SIGNATURE = '**✦ dougle**';
const signatureLine = (line: string) => [SIGNATURE, '*✦ dougle*', '✦ dougle'].includes(line.trim());

export function signed(text: string): boolean {
  const lines = text.trim().split('\n');
  return lines.pop() === SIGNATURE && lines.some(line => line.trim()) && !lines.some(signatureLine);
}

export function withSignature(text: string): string {
  if (signed(text)) return text.trim();
  const body = text.split('\n').filter(line => !signatureLine(line)).join('\n').trim();
  return body ? `${body}\n\n${SIGNATURE}` : '';
}

// A thread reply sits under the question already, so the original link on the first line is left out.
const SLACK_LINK_LINE = /^<?https:\/\/[a-z0-9-]+\.slack\.com\/archives\/\S+>?$/;
export function threadText(text: string): string {
  const lines = text.trim().split('\n');
  if (lines.length > 1 && SLACK_LINK_LINE.test(lines[0].trim())) lines.shift();
  return lines.join('\n').trim();
}

// A written-for-the-asker message can come back in Slack's own mrkdwn (`*bold*`, `•` bullets), for example one
// written earlier and reused. The preview, the rich-text copy and the connector all read standard Markdown, where
// `*x*` is italic, so such text is turned into standard Markdown first. Text that already uses `**` is standard and
// stays as it is; code blocks and code spans are never touched.
const SLACK_BOLD = /(^|[\s(])\*([^\s*](?:[^*\n]*[^\s*])?)\*(?=$|[\s).,!?:;])/g;
export function toStandardMarkdown(text: string): string {
  if (text.includes('**')) return text;
  let fenced = false;
  return text.split('\n').map(line => {
    if (/^\s*```/.test(line)) { fenced = !fenced; return line; }
    if (fenced) return line;
    const codes: string[] = [];
    let out = line.replace(/`[^`]*`/g, code => { codes.push(code); return `\u0000${codes.length - 1}\u0000`; });
    out = out.replace(/^(\s*)•\s*/, '$1- ');
    out = out.replace(SLACK_BOLD, (_all, pre, body) => `${pre}**${body}**`);
    return out.replace(/\u0000(\d+)\u0000/g, (_, i) => codes[Number(i)]);
  }).join('\n');
}

const bullet = /^([ \t]*)[-*+•][ \t]+(.+)$/;
const spaces = (indent: string) => indent.replace(/\t/g, '  ');

// Markdown readers need real list markers and unescaped line breaks at list boundaries.
// Keep hard breaks between ordinary lines so paragraphs retain their spacing.
export function slackPasteText(text: string): string {
  let fenced = false;
  const indent = (s: string) => '\u2003'.repeat(Math.floor(s.replace(/\t/g, '  ').length / 2));
  const code: boolean[] = [];
  const items = new Set<number>();
  const lines = text.split('\n').map((line, i) => {
    if (/^\s*```/.test(line)) { fenced = !fenced; code.push(true); return line; }
    code.push(fenced);
    if (fenced) return line;
    let m = line.match(/^#{1,6}\s+(.*?)\s*#*\s*$/);
    if (m) return m[1] ? `**${m[1].replace(/^\*\*|\*\*$/g, '')}**` : line;
    m = line.match(bullet);
    if (m) {
      items.add(i);
      return `${spaces(m[1])}- ${m[2]}`;
    }
    if (items.has(i - 1) && /^(?:  |\t)/.test(line) && line.trim() && !/^\s*(?:>|\d+[.)]\s)/.test(line)) {
      items.add(i);
      return line.replace(/^[ \t]+/, spaces);
    }
    m = line.match(/^(\s*)(\d+)([.)])\s+(.*)$/);
    if (m) return `${indent(m[1])}${m[2]}\\${m[3]} ${m[4]}`;
    return line;
  });
  const blank = (i: number) => !code[i] && !lines[i].trim();
  const quote = (i: number) => /^\s*>/.test(lines[i]);
  // A blank line between two text lines (neither code nor a quotation) becomes a hard-break line.
  const filled = lines.map((line, i) => {
    if (!blank(i)) return line;
    let a = i - 1; while (a >= 0 && blank(a)) a--;
    let b = i + 1; while (b < lines.length && blank(b)) b++;
    if (a < 0 || b >= lines.length || items.has(a) || items.has(b) || code[a] || code[b] || quote(a) || quote(b)) return line;
    return '\\';
  });
  return filled.map((line, i) => {
    const next = filled[i + 1];
    if (items.has(i + 1)) {
      if (items.has(i) && !bullet.test(next)) return line.trimEnd() + '  ';
      return line;
    }
    if (items.has(i) && next?.trim() && !code[i + 1] && !quote(i + 1)) return line + '\n';
    if (code[i] || next === undefined || !line.trim() || !next.trim() || /^\s*```/.test(next) || /\\$/.test(line)
      || (/^\s*>/.test(next) && !/^\s*>/.test(line))) {
      return line;
    }
    return `${line.replace(/\s+$/, '')}\\`;
  }).join('\n');
}

// Rich-text clipboard readers need a nested list. A continuation stays in its current item.
function clipboardList(lines: string[], start: number) {
  const levels: number[] = [];
  let html = '';
  let i = start;
  for (; i < lines.length; i++) {
    const match = lines[i].match(bullet);
    const depth = spaces(lines[i].match(/^[ \t]*/)![0]).length;
    if (!match) {
      if (!lines[i].trim() || depth < levels[levels.length - 1] + 2 || /^\s*(?:```|>|\d+[.)]\s)/.test(lines[i])) break;
      html += '<br>' + inline(lines[i].trimStart());
      continue;
    }
    while (levels.length && depth < levels[levels.length - 1]) {
      html += '</li></ul>';
      levels.pop();
    }
    if (!levels.length || depth > levels[levels.length - 1]) {
      html += '<ul><li>';
      levels.push(depth);
    } else html += '</li><li>';
    html += inline(match[2]);
  }
  return { html: html + '</li></ul>'.repeat(levels.length), next: i };
}

// The preview keeps its compact lines. Nonbreaking spaces preserve blank lines on mobile.
export function slackPasteHtml(text: string, mode: 'clipboard' | 'preview' = 'clipboard'): string {
  const indent = (s: string) => '\u2003'.repeat(Math.floor(s.replace(/\t/g, '  ').length / 2));
  const lines = text.split('\n');
  const parts: { html: string; block?: boolean }[] = [];
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (/^\s*```/.test(line)) {
      const body: string[] = [];
      while (++i < lines.length && !/^\s*```/.test(lines[i])) body.push(lines[i]);
      parts.push({ html: `<pre><code>${esc(body.join('\n'))}</code></pre>`, block: true });
      continue;
    }
    let m = line.match(/^#{1,6}\s+(.*?)\s*#*\s*$/);
    if (m && m[1]) { parts.push({ html: `<strong>${inline(m[1].replace(/^\*\*|\*\*$/g, ''))}</strong>` }); continue; }
    m = line.match(bullet);
    if (m && mode === 'clipboard') {
      const list = clipboardList(lines, i);
      parts.push({ html: list.html, block: true });
      i = list.next - 1;
      continue;
    }
    if (m) { parts.push({ html: `${indent(m[1])}• ${inline(m[2])}` }); continue; }
    m = line.match(/^(\s*)(\d+[.)])\s+(.*)$/);
    if (m) { parts.push({ html: `${indent(m[1])}${m[2]} ${inline(m[3])}` }); continue; }
    m = line.match(/^\s*>\s?(.*)$/);
    if (m) { parts.push({ html: `<blockquote>${inline(m[1])}</blockquote>`, block: true }); continue; }
    parts.push({ html: line.trim() ? inline(line) : '&nbsp;' });
  }
  return '<div>' + parts.map((p, i) => p.block || i === parts.length - 1 ? p.html : `${p.html}<br>`).join('') + '</div>';
}

// The message written for the person who asked answers the question itself, so it never starts with a link to the
// question (thread). A first line that is only such a link, bare, in <…>, as <url|text> or [text](url), maybe after a
// short label such as "원문:", is left out with the blank lines after it.
const QUESTION_LINK = String.raw`https:\/\/[a-z0-9-]+\.slack\.com\/archives\/[^\s<>|()\]]+`;
const QUESTION_LINK_LINE = new RegExp(String.raw`^(?:[^:：<\[\n]{1,12}[:：]\s*)?(?:<${QUESTION_LINK}(?:\|[^>]*)?>|\[[^\]]*\]\(${QUESTION_LINK}\)|${QUESTION_LINK})$`, 'i');
export function withoutQuestionLink(text: string): string {
  const lines = text.trim().split('\n');
  if (lines.length > 1 && QUESTION_LINK_LINE.test(lines[0].trim())) return lines.slice(1).join('\n').trim();
  return text.trim();
}

// The ID a typed destination is saved under: a channel link becomes its channel ID, as the server does.
export function destId(type: string, value: string): string {
  const v = value.trim();
  if (type !== 'channel') return v;
  const link = v.match(/\/archives\/([CG][A-Z0-9]+)/);
  return link ? link[1] : v.replace(/^#/, '');
}
