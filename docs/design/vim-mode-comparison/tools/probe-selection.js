// 一次性把 VISUAL 模式选区相关的 DOM 真相全部取出来。
(async () => {
  const v = window.__editorView;
  const doc = (n) => {
    const el = document.querySelector(n);
    if (!el) return null;
    return {
      cls: el.className,
      children: el.children.length,
      html: el.innerHTML.slice(0, 400),
      rect: (() => { const r = el.getBoundingClientRect(); return [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)]; })(),
      display: getComputedStyle(el).display,
      position: getComputedStyle(el).position,
      zIndex: getComputedStyle(el).zIndex,
    };
  };

  const before = {
    selectionMain: { ...v.state.selection.main },
    ranges: v.state.selection.ranges.map((r) => ({ from: r.from, to: r.to, empty: r.empty })),
    viewport: { from: v.viewport.from, to: v.viewport.to },
    editor: doc('.cm-editor'),
    scrollerChildren: Array.from(document.querySelector('.cm-scroller')?.children ?? []).map((c) => c.className),
    selectionLayer: doc('.cm-selectionLayer'),
    cursorLayers: document.querySelectorAll('.cm-cursorLayer').length,
    selectionBackgrounds: document.querySelectorAll('.cm-selectionBackground').length,
    nativeSelection: (() => { const s = window.getSelection(); return s ? { text: s.toString(), count: s.rangeCount } : null; })(),
    firstLineHTML: document.querySelector('.cm-line')?.innerHTML.slice(0, 300) ?? null,
  };

  // 强制一次选区事务，看 selection layer 会不会重绘 marker。
  const sel = v.state.selection;
  v.dispatch({ selection: { anchor: sel.main.anchor, head: sel.main.head } });
  await new Promise((ok) => requestAnimationFrame(() => requestAnimationFrame(ok)));

  const after = {
    selectionBackgrounds: document.querySelectorAll('.cm-selectionBackground').length,
    selectionLayerHTML: document.querySelector('.cm-selectionLayer')?.innerHTML.slice(0, 400) ?? null,
  };

  // 再试一次：把选区挪走再挪回来。
  v.dispatch({ selection: { anchor: 0, head: 0 } });
  await new Promise((ok) => requestAnimationFrame(() => requestAnimationFrame(ok)));
  const cleared = document.querySelectorAll('.cm-selectionBackground').length;
  v.dispatch({ selection: { anchor: 0, head: 3 } });
  await new Promise((ok) => requestAnimationFrame(() => requestAnimationFrame(ok)));
  const reselected = document.querySelectorAll('.cm-selectionBackground').length;

  return {
    before,
    after,
    cleared,
    reselected,
    // 主题层：把 selectionBackground 的命中规则算出来
    matchingRules: Array.from(document.styleSheets).flatMap((sheet) => {
      try {
        return Array.from(sheet.cssRules);
      } catch { return []; }
    }).filter((r) => r.selectorText && /selectionBackground/.test(r.selectorText))
      .map((r) => ({ selector: r.selectorText, css: r.style.cssText })),
  };
})()
