// 对比页：查每一行的第一行单元格里到底画了什么。
(async () => {
  const rows = Array.from(document.querySelectorAll('.grid > .rowlabel')).map((r) => r.textContent.trim().split('\n')[0]);
  const cells = Array.from(document.querySelectorAll('.cell'));
  const out = [];
  for (const cell of cells) {
    const sel = cell.querySelector('.cm-selectionBackground');
    const fat = cell.querySelector('.cm-fat-cursor');
    const vimCur = cell.querySelector('.cm-vimCursorLayer');
    const editor = cell.querySelector('.cm-editor');
    out.push({
      paper: cell.parentElement.querySelector('.rowlabel')?.textContent.trim().slice(0, 4) ?? '?',
      treatment: cell.className.replace('cell ', ''),
      focused: editor?.classList.contains('cm-focused') ?? null,
      bandCount: cell.querySelectorAll('.cm-selectionBackground').length,
      bandBg: sel ? getComputedStyle(sel).backgroundColor : null,
      bandRect: sel ? (() => { const r = sel.getBoundingClientRect(); return [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)]; })() : null,
      fatCount: cell.querySelectorAll('.cm-fat-cursor').length,
      fatBg: fat ? getComputedStyle(fat).backgroundColor : null,
      fatRect: fat ? (() => { const r = fat.getBoundingClientRect(); return [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)]; })() : null,
      vimCursorLayer: cell.querySelectorAll('.cm-vimCursorLayer').length,
      firstLine: cell.querySelector('.cm-line')?.innerHTML.slice(0, 160) ?? null,
    });
  }
  return { rows, count: out.length, out };
})()
