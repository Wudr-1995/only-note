// decorations.js — Obsidian-style live preview for the markdown editor.
//
// Walks the @lezer/markdown syntax tree and produces CodeMirror 6
// decorations that hide markdown delimiters and style the visible text.
// Designed to be bundled as part of editor.js (esbuild IIFE).
//
// Imported by editor.js and added to the EditorView extensions; the
// matching .cm-* classes are styled in only-stickies/Editor/Resources/editor.css.

import { EditorView, ViewPlugin, Decoration, WidgetType } from '@codemirror/view';
import { RangeSetBuilder } from '@codemirror/state';
import { syntaxTree } from '@codemirror/language';
import { createHostBridge } from './hostBridge.js';

// --- Helpers ---------------------------------------------------------------

class EmptyBlockquoteWidget extends WidgetType {
  toDOM() {
    const element = document.createElement('span');
    element.className = 'cm-blockquote cm-blockquote-empty';
    element.textContent = '\u200b';
    return element;
  }

  ignoreEvent() {
    return true;
  }
}

class TaskCheckboxWidget extends WidgetType {
  constructor(from, checked) {
    super();
    this.from = from;
    this.checked = checked;
  }

  eq(other) {
    return other.from === this.from && other.checked === this.checked;
  }

  toDOM(view) {
    const element = document.createElement('button');
    element.type = 'button';
    element.className = 'cm-task-checkbox';
    element.setAttribute('aria-label', this.checked ? 'Mark task incomplete' : 'Mark task complete');
    element.setAttribute('aria-checked', String(this.checked));
    element.addEventListener('mousedown', (event) => {
      event.preventDefault();
      const insert = this.checked ? '[ ]' : '[x]';
      view.dispatch({
        changes: { from: this.from, to: this.from + 3, insert },
        selection: view.state.selection,
        userEvent: 'input',
      });
    });
    return element;
  }

  ignoreEvent() {
    return false;
  }
}

class ImagePreviewWidget extends WidgetType {
  constructor(src, alt) {
    super();
    this.src = src;
    this.alt = alt;
  }

  eq(other) {
    return other.src === this.src && other.alt === this.alt;
  }

  toDOM() {
    const element = document.createElement('img');
    element.className = 'cm-image-preview';
    element.src = this.src;
    element.alt = this.alt;
    return element;
  }

  ignoreEvent() {
    return true;
  }
}

function isWholeLineNode(doc, node) {
  const line = doc.lineAt(node.from);
  const before = doc.sliceString(line.from, node.from);
  const after = doc.sliceString(node.to, line.to);
  return before.trim() === '' && after.trim() === '';
}

// Build a `from` -> class map for headings so we can decorate a line
// based on its level (1..6). Covers both `# foo` (ATX) and
// `foo\n====` (Setext) shapes — @lezer/markdown tags them differently
// but the visible result is the same.
const HEADING_CLASSES = {
  ATXHeading1: 'cm-heading-1',
  ATXHeading2: 'cm-heading-2',
  ATXHeading3: 'cm-heading-3',
  ATXHeading4: 'cm-heading-4',
  ATXHeading5: 'cm-heading-5',
  ATXHeading6: 'cm-heading-6',
  SetextHeading1: 'cm-heading-1',
  SetextHeading2: 'cm-heading-2',
};

const CODE_LANGUAGE_ALIASES = {
  py: 'python',
  python: 'python',
  js: 'javascript',
  jsx: 'javascript',
  javascript: 'javascript',
  ts: 'javascript',
  tsx: 'javascript',
  swift: 'swift',
  json: 'json',
  html: 'html',
  css: 'css',
  sh: 'shell',
  bash: 'shell',
  zsh: 'shell',
  shell: 'shell',
};

const CODE_KEYWORDS = {
  python: new Set([
    'and', 'as', 'assert', 'async', 'await', 'break', 'class', 'continue',
    'def', 'del', 'elif', 'else', 'except', 'False', 'finally', 'for',
    'from', 'global', 'if', 'import', 'in', 'is', 'lambda', 'None',
    'nonlocal', 'not', 'or', 'pass', 'raise', 'return', 'True', 'try',
    'while', 'with', 'yield',
  ]),
  javascript: new Set([
    'async', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue',
    'debugger', 'default', 'delete', 'do', 'else', 'export', 'extends',
    'false', 'finally', 'for', 'from', 'function', 'if', 'import', 'in',
    'instanceof', 'let', 'new', 'null', 'of', 'return', 'static', 'super',
    'switch', 'this', 'throw', 'true', 'try', 'typeof', 'undefined', 'var',
    'void', 'while', 'yield',
  ]),
  swift: new Set([
    'actor', 'as', 'associatedtype', 'await', 'break', 'case', 'catch',
    'class', 'continue', 'defer', 'do', 'else', 'enum', 'extension', 'false',
    'for', 'func', 'guard', 'if', 'import', 'in', 'init', 'let', 'nil',
    'private', 'protocol', 'public', 'return', 'self', 'static', 'struct',
    'switch', 'throw', 'throws', 'true', 'try', 'var', 'where', 'while',
  ]),
  shell: new Set([
    'case', 'do', 'done', 'elif', 'else', 'esac', 'export', 'fi', 'for',
    'function', 'if', 'in', 'local', 'then', 'while',
  ]),
};

function normalizeCodeLanguage(info) {
  const firstWord = (info || '').trim().split(/\s+/)[0].toLowerCase();
  return CODE_LANGUAGE_ALIASES[firstWord] || firstWord || null;
}

function codeTokenRanges(text, language) {
  const keywords = CODE_KEYWORDS[language] || new Set();
  const ranges = [];
  const patterns = [
    { className: 'cm-code-comment', regex: /\/\/.*|#.*|<!--[\s\S]*?-->/g },
    { className: 'cm-code-string', regex: /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`/g },
    { className: 'cm-code-number', regex: /\b\d+(?:\.\d+)?\b/g },
    { className: 'cm-code-keyword', regex: /\b[A-Za-z_][A-Za-z0-9_]*\b/g, keywordOnly: true },
  ];

  const overlaps = (from, to) => ranges.some((range) => from < range.to && to > range.from);

  for (const pattern of patterns) {
    pattern.regex.lastIndex = 0;
    let match = pattern.regex.exec(text);
    while (match) {
      const token = match[0];
      const from = match.index;
      const to = from + token.length;
      if ((!pattern.keywordOnly || keywords.has(token)) && !overlaps(from, to)) {
        ranges.push({ from, to, className: pattern.className });
      }
      match = pattern.regex.exec(text);
    }
  }

  return ranges.sort((a, b) => a.from - b.from || a.to - b.to);
}

// Iterate over a node's direct children, calling `cb(child)` for each.
// This is the API the cursor exposes — `firstChild` then repeated
// `nextSibling`. We avoid the deep `iterate({ enter, leave })` walker
// because we want to add decorations in tree-cursor order, and we want
// to handle "hide the mark children, mark the content" patterns with
// full control over which children we touch.
function forEachChild(parent, cb) {
  let child = parent.firstChild;
  while (child) {
    cb(child);
    child = child.nextSibling;
  }
}

// Compute the union of byte ranges that should NOT be hidden (i.e. the
// content range of a node, excluding its mark children). Returns null
// if every byte is hidden (or the node has no content).
function contentRange(node) {
  if (!node.firstChild) {
    return null;
  }
  const first = node.firstChild;
  const last = node.lastChild;
  const from = first.to;
  const to = last.from;
  if (to <= from) {
    return null;
  }
  return { from, to };
}

// Advance `from` past any whitespace characters up to `to`.
function skipWhitespace(doc, from, to) {
  let pos = from;
  while (pos < to) {
    const ch = doc.sliceString(pos, pos + 1);
    if (ch !== ' ' && ch !== '\t') break;
    pos++;
  }
  return pos;
}

function addCodeHighlights(doc, add, from, to, language) {
  if (!language) return;
  const text = doc.sliceString(from, to);
  for (const token of codeTokenRanges(text, language)) {
    add(
      from + token.from,
      from + token.to,
      Decoration.mark({ class: token.className }),
    );
  }
}

function openableLinkURL(url) {
  const text = (url || '').trim();
  return /^(https?:\/\/|mailto:)/i.test(text) ? text : null;
}

function openMarkdownLinkOnCommandClick(host) {
  return EditorView.domEventHandlers({
    mousedown(event) {
      if (!event.metaKey) return false;
      const target = event.target;
      const link = typeof target?.closest === 'function'
        ? target.closest('.cm-link[data-url]')
        : null;
      const url = openableLinkURL(link?.getAttribute('data-url'));
      if (!url) return false;
      event.preventDefault();
      event.stopPropagation();
      host.emit('openURL', { text: url });
      return true;
    },
  });
}

function imageParts(doc, node) {
  let firstMark = null;
  let labelEndMark = null;
  let url = null;
  forEachChild(node, (child) => {
    if (child.name === 'LinkMark') {
      if (!firstMark) firstMark = child;
      else if (!labelEndMark) labelEndMark = child;
    } else if (child.name === 'URL') {
      url = child;
    }
  });
  if (!firstMark || !labelEndMark || !url) return null;
  return {
    alt: doc.sliceString(firstMark.to, labelEndMark.from),
    src: doc.sliceString(url.from, url.to),
  };
}

function imagePreviewURL(src) {
  const text = (src || '').trim();
  const assetsPrefix = '../assets/';
  const root = globalThis.window?.__editorAssetsRootURL ?? globalThis.__editorAssetsRootURL;
  if (!root || !text.startsWith(assetsPrefix)) return text;
  const base = root.endsWith('/') ? root : `${root}/`;
  const relativeAssetPath = text.slice(assetsPrefix.length)
    .split('/')
    .map((part) => encodeURIComponent(decodeURIComponent(part)))
    .join('/');
  return new URL(relativeAssetPath, base).toString();
}

// --- The walker ------------------------------------------------------------

function reportError(host, context, err) {
  const stack = (err && err.stack) || '(no stack)';
  const firstFrame = stack.split('\n').slice(0, 3).join(' | ');
  host.emit('error', { text: `${context}: ${err && err.message} :: ${firstFrame}` });
}

// Walks the syntax tree, pushing decorations into `builder` in
// non-decreasing `from` order. The cursor's pre-order traversal
// naturally satisfies the RangeSetBuilder contract.
//
// `visit()` and `add()` are both wrapped in try/catch so that a
// single bad node or a single RangeSetBuilder violation only drops
// the offending decoration — the rest of the walk continues. This
// keeps the editor responsive even on tree shapes we don't yet
// handle.
//
// Cursor-on-line rule (Obsidian live preview):
// `Decoration.replace({})` creates an *atomic* range — the cursor
// can't be placed inside it, and if the doc ends with a replaced
// range, the cursor that should be at the end is pulled to before
// the range. That broke `# ` typing: replacing the `#` while the
// cursor was at end-of-doc=1 pulled it to 0, so the next character
// got inserted before the `#`. Fix: don't hide marks on the line
// (or, for multi-line blocks, in the block) that contains the
// cursor or selection. Caller passes the cursor/selection lines so
// `addHide()` can skip the replace and leave the raw mark visible
// while the user is editing that line.
function buildDecorations(view, host) {
  const builder = new RangeSetBuilder();
  const tree = syntaxTree(view.state);
  if (!tree) {
    return builder.finish();
  }

  // Active lines: any line containing the selection head or anchor.
  // A mark whose start position is on an active line is *not* hidden
  // — the raw markdown stays visible so the user can edit it. We
  // also keep an `isInActiveRange` predicate for block-level nodes
  // (Setext headings, fenced code) where the cursor anywhere inside
  // the block should keep the whole block raw.
  const sel = view.state.selection.main;
  const doc = view.state.doc;
  const headLine = doc.lineAt(sel.head).number;
  const anchorLine = sel.anchor === sel.head ? headLine : doc.lineAt(sel.anchor).number;
  const activeLines = new Set([headLine, anchorLine]);
  const isOnActiveLine = (pos) => activeLines.has(doc.lineAt(pos).number);
  const isInActiveRange = (from, to) => {
    return (sel.head >= from && sel.head <= to) ||
           (sel.anchor >= from && sel.anchor <= to);
  };

  // Tracks the highest `from` we've added so we can assert the
  // ordering invariant. (RangeSetBuilder throws if you violate it, but
  // a clear error beats a confusing one in production.)
  let lastFrom = -1;
  const add = (from, to, deco) => {
    if (from < lastFrom) {
      reportError(host, 'add', new Error(`out-of-order: from=${from} < lastFrom=${lastFrom}`));
      return;
    }
    try {
      builder.add(from, to, deco);
      // Only update on success: if the builder throws, the next add
      // at a higher `from` must still see the previous `lastFrom`,
      // not the failed range's `from`.
      lastFrom = from;
    } catch (err) {
      reportError(host, `add(${from},${to},${deco && deco.constructor && deco.constructor.name})`, err);
    }
  };

  // Hide-mark helper. Skips the replace if the mark is on a line the
  // user is currently editing (cursor/selection). `keepIfActiveRange`
  // takes a [from, to] block range — used by Setext heading and
  // fenced code where the cursor inside *any* line of the block
  // means the whole block stays raw.
  const addHide = (from, to, keepIfActiveRange) => {
    if (isOnActiveLine(from)) return;
    if (keepIfActiveRange && isInActiveRange(keepIfActiveRange[0], keepIfActiveRange[1])) return;
    add(from, to, Decoration.replace({}));
  };

  const visit = (node) => {
    const name = node.name;
    let skipChildren = false;
    try {

    // --- ATX / Setext headings --------------------------------------
    if (name in HEADING_CLASSES) {
      const isSetext = name.startsWith('Setext');
      const keepRange = isSetext ? [node.from, node.to] : undefined;
      // Find the HeaderMark so we can style only the content AFTER it.
      // If the mark covered [node.from, node.to), it would overlap the
      // HeaderMark range that `addHide` tries to replace — and the
      // replace would be silently dropped by the RangeSetBuilder.
      let headerMarkEnd = node.from;
      let child = node.firstChild;
      while (child) {
        if (child.name === 'HeaderMark') {
          headerMarkEnd = child.to;
          addHide(child.from, child.to, keepRange);
          break;
        }
        child = child.nextSibling;
      }
      // Only apply heading styling on inactive lines and only on the
      // content after the `#` mark.
      if (!isOnActiveLine(node.from) && headerMarkEnd < node.to) {
        add(headerMarkEnd, node.to, Decoration.mark({ class: HEADING_CLASSES[name] }));
      }
    }
    // --- Strong emphasis (`**x**` / `__x__`) ------------------------
    else if (name === 'StrongEmphasis') {
      // The first child is the opening EmphasisMark, the last child is
      // the closing one. Hide the opening one first (lowest `from`),
      // then add the inner mark, then hide the closing one.
      const first = node.firstChild;
      const last = node.lastChild;
      if (first && first.name === 'EmphasisMark') {
        addHide(first.from, first.to);
      }
      const cr = contentRange(node);
      if (cr) {
        add(cr.from, cr.to, Decoration.mark({ class: 'cm-strong' }));
      }
      if (last && last.name === 'EmphasisMark' && last !== first) {
        addHide(last.from, last.to);
      }
    }
    // --- Emphasis (`*x*` / `_x_`) -----------------------------------
    else if (name === 'Emphasis') {
      const first = node.firstChild;
      const last = node.lastChild;
      if (first && first.name === 'EmphasisMark') {
        addHide(first.from, first.to);
      }
      const cr = contentRange(node);
      if (cr) {
        add(cr.from, cr.to, Decoration.mark({ class: 'cm-em' }));
      }
      if (last && last.name === 'EmphasisMark' && last !== first) {
        addHide(last.from, last.to);
      }
    }
    // --- Strikethrough (`~~x~~`) -----------------------------------
    else if (name === 'Strikethrough') {
      const first = node.firstChild;
      const last = node.lastChild;
      if (first && first.name === 'StrikethroughMark') {
        addHide(first.from, first.to);
      }
      const cr = contentRange(node);
      if (cr) {
        add(cr.from, cr.to, Decoration.mark({ class: 'cm-strikethrough' }));
      }
      if (last && last.name === 'StrikethroughMark' && last !== first) {
        addHide(last.from, last.to);
      }
    }
    // --- Inline code (`` `x` ``) ------------------------------------
    else if (name === 'InlineCode') {
      const first = node.firstChild;
      const last = node.lastChild;
      if (first && first.name === 'CodeMark') {
        addHide(first.from, first.to);
      }
      const cr = contentRange(node);
      if (cr) {
        add(cr.from, cr.to, Decoration.mark({ class: 'cm-inline-code' }));
      }
      if (last && last.name === 'CodeMark' && last !== first) {
        addHide(last.from, last.to);
      }
    }
    // --- Markdown image (`![alt](url)`) -----------------------------
    else if (name === 'Image') {
      skipChildren = true;
      const image = imageParts(view.state.doc, node);
      if (image && !isOnActiveLine(node.from)) {
        const wholeLine = isWholeLineNode(view.state.doc, node);
        const line = wholeLine ? view.state.doc.lineAt(node.from) : null;
        if (wholeLine) {
          add(line.from, line.from, Decoration.line({ class: 'cm-image-preview-line' }));
        }
        add(node.from, node.to, Decoration.replace({
          widget: new ImagePreviewWidget(imagePreviewURL(image.src), image.alt),
        }));
      }
    }
    // --- Markdown link (`[label](url)`) -----------------------------
    else if (name === 'Link') {
      let firstMark = null;
      let labelEndMark = null;
      let destinationStartMark = null;
      let url = null;
      let lastMark = null;
      forEachChild(node, (child) => {
        if (child.name === 'LinkMark') {
          if (!firstMark) firstMark = child;
          else if (!labelEndMark) labelEndMark = child;
          else if (!destinationStartMark) destinationStartMark = child;
          lastMark = child;
        } else if (child.name === 'URL') {
          url = child;
        }
      });

      const urlText = url ? openableLinkURL(view.state.doc.sliceString(url.from, url.to)) : null;
      if (firstMark && labelEndMark && firstMark.to < labelEndMark.from) {
        addHide(firstMark.from, firstMark.to);
        add(firstMark.to, labelEndMark.from, Decoration.mark({
          class: 'cm-link',
          attributes: urlText ? { 'data-url': urlText } : {},
        }));
        addHide(labelEndMark.from, labelEndMark.to);
      }
      if (destinationStartMark) {
        addHide(destinationStartMark.from, destinationStartMark.to);
      }
      if (url) {
        addHide(url.from, url.to);
      }
      if (lastMark && lastMark !== labelEndMark && lastMark !== destinationStartMark) {
        addHide(lastMark.from, lastMark.to);
      }
    }
    // --- Quote mark (`>`) ------------------------------------------
    // A QuoteMark lives at the start of a quoted line. lezer/markdown
    // surfaces the leading `>` of every quoted line — including the
    // inner `>`s that are children of the Blockquote's Paragraph
    // (rather than direct children of the Blockquote). Hiding only
    // the outermost QuoteMark leaves the inner ones visible, which
    // the user sees as an "extra `>`" inside a blockquote. A leaf
    // handler here catches every QuoteMark the walker visits, no
    // matter how deeply it's nested in a Paragraph.
    else if (name === 'QuoteMark') {
      addHide(node.from, node.to);
    }
    // --- Indented code block (4+ leading spaces) -------------------
    else if (name === 'CodeBlock') {
      if (node.to > node.from && !isOnActiveLine(node.from)) {
        add(node.from, node.to, Decoration.mark({ class: 'cm-code-block' }));
      }
    }
    // --- Fenced code block (``` ```) -------------------------------
    else if (name === 'FencedCode') {
      let language = null;
      let child = node.firstChild;
      while (child) {
        if (child.name === 'CodeMark') {
          addHide(child.from, child.to);
        } else if (child.name === 'CodeInfo') {
          language = normalizeCodeLanguage(view.state.doc.sliceString(child.from, child.to));
          addHide(child.from, child.to);
        } else if (child.to > child.from && !isOnActiveLine(child.from)) {
          add(child.from, child.to, Decoration.mark({ class: 'cm-code-block' }));
          addCodeHighlights(view.state.doc, add, child.from, child.to, language);
        }
        child = child.nextSibling;
      }
    }
    // --- Block quote (`> ...`) --------------------------------------
    else if (name === 'Blockquote') {
      skipChildren = true;
      forEachChild(node, (child) => {
        if (child.name === 'QuoteMark') {
          const line = view.state.doc.lineAt(child.from);
          const hideEnd = skipWhitespace(view.state.doc, child.to, line.to);
          if (hideEnd >= line.to && !isOnActiveLine(child.from)) {
            add(child.from, line.to, Decoration.replace({ widget: new EmptyBlockquoteWidget() }));
          } else {
            addHide(child.from, hideEnd);
          }
        } else if (child.name === 'Paragraph') {
          let cursor = child.from;
          let c = child.firstChild;
          while (c) {
            if (c.name === 'QuoteMark') {
              if (cursor < c.from && !isOnActiveLine(cursor)) {
                add(cursor, c.from, Decoration.mark({ class: 'cm-blockquote' }));
              }
              const hideEnd = skipWhitespace(view.state.doc, c.to, child.to);
              addHide(c.from, hideEnd);
              cursor = hideEnd;
            } else {
              cursor = c.to;
            }
            c = c.nextSibling;
          }
          if (cursor < child.to && !isOnActiveLine(cursor)) {
            add(cursor, child.to, Decoration.mark({ class: 'cm-blockquote' }));
          }
        }
      });
    }
    // --- List item containing a task marker -------------------------
    else if (name === 'ListItem') {
      decorateListItem(view.state.doc, addHide, node);
    }
    // --- Task list (`- [ ] task`, `- [x] done`) ---------------------
    else if (name === 'Task') {
      skipChildren = true;
      forEachChild(node, (child) => {
        if (child.name !== 'TaskMarker') return;
        const marker = view.state.doc.sliceString(child.from, child.to);
        const checked = marker[1] === 'x' || marker[1] === 'X';
        add(child.from, child.to, Decoration.replace({
          widget: new TaskCheckboxWidget(child.from, checked),
        }));
      });
    }
    // --- Bullet list (`-` / `*` / `+`) ------------------------------
    else if (name === 'BulletList') {
      // Handled per ListItem so decoration ranges stay in document order.
    }
    // --- Ordered list (`1.`, `2.`, ...) ------------------------------
    else if (name === 'OrderedList') {
      // Handled per ListItem so decoration ranges stay in document order.
    }

    // Recurse into children in document order. Pre-order traversal
    // matches the natural byte order and satisfies RangeSetBuilder.
    //
    // NOTE: For StrongEmphasis / Emphasis / InlineCode / Heading /
    // FencedCode, the branch above already called addHide on specific
    // children (EmphasisMark, CodeMark, HeaderMark, etc.). This
    // recursion visits those same children again. Currently safe
    // because those node types have no dedicated `else if` handler
    // here — they only match the generic child iteration. If you add
    // a handler for EmphasisMark, CodeMark, or HeaderMark, the mark
    // will be processed twice (once by the parent, once by this
    // recursion). Either skip those types in the new handler, or
    // filter them out of the forEachChild call above.
    if (!skipChildren) {
      forEachChild(node, visit);
    }

    } catch (err) {
      // Drop the offending node's decorations and continue. A bug
      // here used to leave the editor's view layer in a half-rendered
      // state, freezing the cursor; per-node recovery keeps typing
      // working even when a particular tree shape trips us up.
      reportError(host, `visit(${name})`, err);
    }
  };

  // `tree` is a @lezer/markdown `Tree`; the walker recurses via the
  // SyntaxNode API (`firstChild` / `nextSibling` / `name`), so we start
  // from the root SyntaxNode. Passing the Tree itself would silently
  // produce zero decorations because Tree has none of those properties.
  visit(tree.topNode);

  try {
    return builder.finish();
  } catch (err) {
    reportError(host, 'builder.finish', err);
    return Decoration.none;
  }
}

// Keep `ListMark` visible. Unlike emphasis/code/heading delimiters,
// list bullets and numbers are structural editing anchors: after
// pressing Enter, the generated `- ` / `2. ` is the main visible cue
// that the user is still inside a list. Hiding it on inactive lines
// also makes transient selection races look like the marker vanished.
function decorateListItem(doc, addHide, listItem) {
  const listMark = listItem.firstChild?.name === 'ListMark' ? listItem.firstChild : null;
  const next = listMark?.nextSibling;
  if (listMark && next?.name === 'Task') {
    addHide(listMark.from, skipWhitespace(doc, listMark.to, next.from));
  }
}

// --- The plugin ------------------------------------------------------------

// ViewPlugin that recomputes decorations on doc / viewport changes.
// `decorations: v => v.decorations` is the standard CodeMirror 6
// pattern for exposing a `RangeSet` from a plugin instance.
//
// `update()` is wrapped in try/catch because an exception thrown while
// re-decorating (e.g. a RangeSetBuilder ordering violation on an
// unexpected tree shape) would otherwise leave the editor in a
// half-rendered state: documents stay editable, the cursor stops
// being redrawn, and the next keystroke is inserted at the stale
// position. Falling back to the previous decoration set is a safe
// degradation — the worst case is some undecorated markdown, not a
// frozen editor.
export function markdownDecorations(host = createHostBridge()) {
  return [
    ViewPlugin.fromClass(
      class {
        constructor(view) {
          this.decorations = buildDecorations(view, host);
        }
        update(update) {
          // Rebuild on selection change too: the cursor-on-line rule
          // means a mark that was hidden last frame should become raw
          // the moment the cursor enters its line (and vice versa).
          // Without `selectionSet`, the editor would still show the
          // hidden mark until the next doc edit, which feels janky.
          if (update.docChanged || update.viewportChanged || update.selectionSet) {
            try {
              this.decorations = buildDecorations(update.view, host);
            } catch (err) {
              // If we got here, the per-node try/catch didn't catch it
              // (probably a failure in builder.finish() or
              // syntaxTree()). Keep the previous decoration set; the
              // per-node walker will catch most future failures.
              reportError(host, 'update.buildDecorations', err);
            }
          }
        }
      },
      { decorations: (v) => v.decorations },
    ),
    openMarkdownLinkOnCommandClick(host),
  ];
}
