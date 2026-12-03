// Offline Markdown renderer used by the Quick Look extension and the host app.
// Swift calls window.render(markdownText) after the page loads.
import MarkdownIt from 'markdown-it';
import footnote from 'markdown-it-footnote';
import taskLists from 'markdown-it-task-lists';
import { full as emoji } from 'markdown-it-emoji';
import deflist from 'markdown-it-deflist';
import sub from 'markdown-it-sub';
import sup from 'markdown-it-sup';
import mark from 'markdown-it-mark';
import abbr from 'markdown-it-abbr';
import container from 'markdown-it-container';
import frontMatter from 'markdown-it-front-matter';
import anchor from 'markdown-it-anchor';
import toc from 'markdown-it-toc-done-right';
import katexPluginModule from '@vscode/markdown-it-katex';
import alerts from 'markdown-it-github-alerts';
import katex from 'katex';
import hljs from 'highlight.js';
import { instance as vizInstance } from '@viz-js/viz';

const katexPlugin = katexPluginModule.default ?? katexPluginModule;
let frontMatterText = null;

const md = new MarkdownIt({
  html: true,
  linkify: true,
  typographer: true,
  highlight(code, lang) {
    if (lang && hljs.getLanguage(lang)) {
      try {
        return `<pre class="hljs"><code>${hljs.highlight(code, { language: lang, ignoreIllegals: true }).value}</code></pre>`;
      } catch (_) { /* fall through to plain */ }
    }
    return `<pre class="hljs"><code>${md.utils.escapeHtml(code)}</code></pre>`;
  },
})
  .use(footnote)
  .use(taskLists, { label: true })
  .use(emoji)
  .use(deflist)
  .use(sub)
  .use(sup)
  .use(mark)
  .use(abbr)
  .use(frontMatter, (fm) => { frontMatterText = fm; })
  .use(anchor)
  .use(toc)
  .use(katexPlugin, { throwOnError: false })
  .use(alerts);

// ::: note|tip|info|warning|danger|caution|important|details [title]
const ADMONITIONS = ['note', 'tip', 'info', 'warning', 'danger', 'caution', 'important', 'details'];
for (const name of ADMONITIONS) {
  md.use(container, name, {
    render(tokens, idx) {
      const token = tokens[idx];
      if (token.nesting !== 1) return name === 'details' ? '</details>\n' : '</div>\n';
      const title = md.utils.escapeHtml(token.info.trim().slice(name.length).trim());
      if (name === 'details') return `<details><summary>${title || 'Details'}</summary>\n`;
      const label = title || name[0].toUpperCase() + name.slice(1);
      return `<div class="admonition ${name}"><p class="admonition-title">${label}</p>\n`;
    },
  });
}

// Diagram / math fences.
const defaultFence = md.renderer.rules.fence;
md.renderer.rules.fence = (tokens, idx, options, env, self) => {
  const token = tokens[idx];
  const lang = token.info.trim().split(/\s+/)[0].toLowerCase();
  if (lang === 'mermaid') return `<pre class="mermaid">${md.utils.escapeHtml(token.content)}</pre>`;
  if (lang === 'dot' || lang === 'graphviz') {
    return `<div class="graphviz" data-src="${encodeURIComponent(token.content)}"></div>`;
  }
  if (lang === 'math' || lang === 'latex' || lang === 'katex' || lang === 'tex') {
    return `<div class="math-block">${katex.renderToString(token.content, { displayMode: true, throwOnError: false })}</div>`;
  }
  return defaultFence(tokens, idx, options, env, self);
};

async function renderGraphviz(root) {
  const nodes = root.querySelectorAll('.graphviz');
  if (nodes.length === 0) return;
  const viz = await vizInstance();
  for (const el of nodes) {
    try {
      el.appendChild(viz.renderSVGElement(decodeURIComponent(el.dataset.src)));
    } catch (err) {
      el.textContent = `Graphviz error: ${err.message ?? err}`;
      el.classList.add('render-error');
    }
  }
}

async function renderMermaid() {
  const mermaid = globalThis.mermaid;
  if (!mermaid || !document.querySelector('.mermaid')) return;
  const dark = matchMedia('(prefers-color-scheme: dark)').matches;
  mermaid.initialize({ startOnLoad: false, theme: dark ? 'dark' : 'default', securityLevel: 'strict' });
  await mermaid.run({ querySelector: '.mermaid', suppressErrors: true });
}

window.render = async (text) => {
  frontMatterText = null;
  const body = md.render(text);
  const fm = frontMatterText ? `<pre class="front-matter">${md.utils.escapeHtml(frontMatterText)}</pre>` : '';
  const root = document.getElementById('content');
  root.innerHTML = fm + body;
  await Promise.allSettled([renderMermaid(), renderGraphviz(root)]);
  return true;
};
