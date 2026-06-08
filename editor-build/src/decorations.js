// decorations.js — Obsidian-style live preview for the markdown editor.
//
// Walks the @lezer/markdown syntax tree and produces CodeMirror 6
// decorations that hide markdown delimiters and style the visible text.
// Designed to be bundled as part of editor.js (esbuild IIFE).
//
// Phase 3a: this file is exported as a CodeMirror Extension (ViewPlugin).
// Phase 3b: editor.js will import { markdownDecorations } and add it to
// the extension list, and the matching .cm-* classes will be styled in
// editor.css.

import { ViewPlugin, Decoration, WidgetType } from '@codemirror/view';
import { RangeSetBuilder } from '@codemirror/state';
import { syntaxTree } from '@codemirror/language';

// --- Widgets ---------------------------------------------------------------

// Renders the bullet glyph (`•`) that replaces a hidden `-` / `*` / `+`
// list marker. CSS in Phase 3b will style `.cm-bullet-glyph` for color
// and spacing.
class BulletWidget extends WidgetType {
  toDOM() {
    const el = document.createElement('span');
    el.className = 'cm-bullet-glyph';
    el.textContent = '•';
    return el;
  }
  // Don't capture pointer events — clicks should pass through to the
  // editor so the cursor can be placed at the bullet position.
  ignoreEvent() {
    return true;
  }
}

// Ordered list markers (`1.`, `2.`, ...). Each widget instance carries
// its 1-based index in the list and renders the literal marker text,
// so the list reads correctly even before any CSS counters are wired
// up. CSS in editor.css colors and spaces `.cm-ordered-bullet-glyph`.
class OrderedBulletWidget extends WidgetType {
  constructor(index) {
    super();
    this.index = index;
  }
  toDOM() {
    const el = document.createElement('span');
    el.className = 'cm-ordered-bullet-glyph';
    el.textContent = `${this.index}. `;
    return el;
  }
  ignoreEvent() {
    return true;
  }
}

// --- Helpers ---------------------------------------------------------------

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
  // The first/last children of emphasis/strong/inline-code are the
  // opening and closing EmphasisMark/CodeMark. The content lives
  // strictly inside them.
  const first = node.firstChild;
  const last = node.lastChild;
  const from = first.to;
  const to = last.from;
  if (to <= from) {
    return null;
  }
  return { from, to };
}

// --- The walker ------------------------------------------------------------

// Walks the syntax tree, pushing decorations into `builder` in
// non-decreasing `from` order. The cursor's pre-order traversal
// naturally satisfies the RangeSetBuilder contract.
function buildDecorations(view) {
  const builder = new RangeSetBuilder();
  const tree = syntaxTree(view.state);
  if (!tree) {
    return builder.finish();
  }

  // Tracks the highest `from` we've added so we can assert the
  // ordering invariant. (RangeSetBuilder throws if you violate it, but
  // a clear error beats a confusing one in production.)
  let lastFrom = -1;
  const add = (from, to, deco) => {
    if (from < lastFrom) {
      // Should never happen with a pre-order cursor walk, but guard
      // anyway.
      return;
    }
    lastFrom = from;
    builder.add(from, to, deco);
  };

  // Pre-order DFS over the syntax tree. At each node we run a `visit`
  // callback that knows how to add decorations for that node type.
  // Recursing into children first would mean decorations from outer
  // nodes are added before inner ones; we want the opposite, so we
  // `visit` first, then descend.
  //
  // Two passes per node:
  //   1. `preVisit` runs line-style decorations for this node (they
  //      have the lowest startSide and are added before everything
  //      else for this range). Doing this first also avoids the case
  //      where a child adds a replace that pushes lastFrom past the
  //      parent's `from`.
  //   2. `visit` adds inline hides / marks in document order, then
  //      recurses into children.
  const preVisit = (node) => {
    const name = node.name;
    const from = node.from;
    const to = node.to;
    if (name in HEADING_CLASSES) {
      add(from, to, Decoration.line({ attributes: { class: HEADING_CLASSES[name] } }));
    } else if (name === 'FencedCode' || name === 'CodeBlock') {
      add(from, to, Decoration.line({ attributes: { class: 'cm-code-block' } }));
    } else if (name === 'Blockquote') {
      add(from, to, Decoration.line({ attributes: { class: 'cm-blockquote' } }));
    }
  };

  const visit = (node) => {
    const name = node.name;

    // Line decorations first (smallest startSide, satisfies the
    // RangeSetBuilder sort key). They share `from` with the node.
    preVisit(node);

    // --- ATX / Setext headings --------------------------------------
    if (name in HEADING_CLASSES) {
      // For ATX headings (`# foo`), the HeaderMark is the first child.
      // For Setext headings (`foo\n====`), the HeaderMark is the last
      // child (the `====` / `----` underline). Scan all children to
      // find whichever holds the mark and hide it.
      let child = node.firstChild;
      while (child) {
        if (child.name === 'HeaderMark') {
          add(child.from, child.to, Decoration.replace({}));
          break;
        }
        child = child.nextSibling;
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
        add(first.from, first.to, Decoration.replace({}));
      }
      const cr = contentRange(node);
      if (cr) {
        add(cr.from, cr.to, Decoration.mark({ class: 'cm-strong' }));
      }
      if (last && last.name === 'EmphasisMark' && last !== first) {
        add(last.from, last.to, Decoration.replace({}));
      }
    }
    // --- Emphasis (`*x*` / `_x_`) -----------------------------------
    else if (name === 'Emphasis') {
      const first = node.firstChild;
      const last = node.lastChild;
      if (first && first.name === 'EmphasisMark') {
        add(first.from, first.to, Decoration.replace({}));
      }
      const cr = contentRange(node);
      if (cr) {
        add(cr.from, cr.to, Decoration.mark({ class: 'cm-em' }));
      }
      if (last && last.name === 'EmphasisMark' && last !== first) {
        add(last.from, last.to, Decoration.replace({}));
      }
    }
    // --- Inline code (`` `x` ``) ------------------------------------
    else if (name === 'InlineCode') {
      const first = node.firstChild;
      const last = node.lastChild;
      if (first && first.name === 'CodeMark') {
        add(first.from, first.to, Decoration.replace({}));
      }
      const cr = contentRange(node);
      if (cr) {
        add(cr.from, cr.to, Decoration.mark({ class: 'cm-inline-code' }));
      }
      if (last && last.name === 'CodeMark' && last !== first) {
        add(last.from, last.to, Decoration.replace({}));
      }
    }
    // --- Fenced code block (``` ```) -------------------------------
    else if (name === 'FencedCode') {
      // FencedCode children in document order: opening CodeMark,
      // optional CodeInfo, content (CodeText), closing CodeMark.
      // Add hides in document order so RangeSetBuilder's non-
      // decreasing `from` invariant holds.
      let child = node.firstChild;
      while (child) {
        if (child.name === 'CodeMark') {
          add(child.from, child.to, Decoration.replace({}));
        } else if (child.name === 'CodeInfo') {
          add(child.from, child.to, Decoration.replace({}));
        }
        child = child.nextSibling;
      }
    }
    // --- Block quote (`> ...`) --------------------------------------
    else if (name === 'Blockquote') {
      // There can be one QuoteMark per line.
      forEachChild(node, (child) => {
        if (child.name === 'QuoteMark') {
          add(child.from, child.to, Decoration.replace({}));
        }
      });
    }
    // --- Bullet list (`-` / `*` / `+`) ------------------------------
    else if (name === 'BulletList') {
      forEachChild(node, (listItem) => {
        if (listItem.name !== 'ListItem') return;
        decorateListItem(listItem, add);
      });
    }
    // --- Ordered list (`1.`, `2.`, ...) ------------------------------
    else if (name === 'OrderedList') {
      // Count ListItem children (1-based) so the widget can render the
      // literal marker text. @lezer/markdown's ListItem is a single
      // node per line, so a simple increment matches the visual order.
      let index = 0;
      forEachChild(node, (listItem) => {
        if (listItem.name !== 'ListItem') return;
        index += 1;
        decorateListItem(listItem, add, index);
      });
    }

    // Recurse into children in document order. Pre-order traversal
    // matches the natural byte order and satisfies RangeSetBuilder.
    forEachChild(node, visit);
  };

  visit(tree);

  return builder.finish();
}

// Decorate one list item: hide its `ListMark` and replace it with a
// widget. `index` is the 1-based position of this item in its parent
// list — only used by `OrderedBulletWidget` to render `${index}. `;
// bullet lists pass nothing and get the static `•` widget. The
// widget is placed at `side: -1` so it renders before the content,
// mirroring the position of the original marker.
function decorateListItem(listItem, add, index) {
  let child = listItem.firstChild;
  while (child) {
    if (child.name === 'ListMark') {
      const markFrom = child.from;
      const markTo = child.to;
      const widget = index != null
        ? new OrderedBulletWidget(index)
        : new BulletWidget();
      // Replace the mark with the widget. CodeMirror renders the
      // widget at the start of the range, then continues with the
      // remaining text after the mark — so the content (text after
      // the marker) stays in place.
      add(markFrom, markTo, Decoration.replace({ widget, side: -1 }));
      break;
    }
    child = child.nextSibling;
  }
}

// --- The plugin ------------------------------------------------------------

// ViewPlugin that recomputes decorations on doc / viewport changes.
// `decorations: v => v.decorations` is the standard CodeMirror 6
// pattern for exposing a `RangeSet` from a plugin instance.
export function markdownDecorations() {
  return ViewPlugin.fromClass(
    class {
      constructor(view) {
        this.decorations = buildDecorations(view);
      }
      update(update) {
        if (update.docChanged || update.viewportChanged) {
          this.decorations = buildDecorations(update.view);
        }
      }
    },
    { decorations: (v) => v.decorations },
  );
}
