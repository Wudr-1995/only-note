// 一次取齐评审关心的几个事实：粗光标、细光标、active line、选区带。
(async () => {
  const v = window.__editorView;
  const pick = (sel) => {
    const el = document.querySelector(sel);
    if (!el) return null;
    const cs = getComputedStyle(el);
    const r = el.getBoundingClientRect();
    return {
      text: el.textContent,
      rect: [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)],
      background: cs.backgroundColor,
      color: cs.color,
      borderLeft: cs.borderLeft,
      outline: cs.outline,
      opacity: cs.opacity,
      display: cs.display,
    };
  };
  const activeLines = Array.from(document.querySelectorAll('.cm-activeLine')).map((el) => ({
    bg: getComputedStyle(el).backgroundColor,
    text: el.textContent.slice(0, 30),
  }));
  return {
    mode: v.state.selection.main.empty ? 'normal' : 'visual',
    fatCursor: pick('.cm-fat-cursor'),
    thinCursor: pick('.cm-cursor'),
    vimCursorLayerChildren: document.querySelector('.cm-vimCursorLayer')?.children.length ?? null,
    activeLines,
    selectionBackgrounds: document.querySelectorAll('.cm-selectionBackground').length,
    band: pick('.cm-selectionBackground'),
    editorCls: document.querySelector('.cm-editor')?.className,
  };
})()
