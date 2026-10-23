// 验证选区色在「聚焦」与「失焦」两种状态下都命中我们自己的规则。
(async () => {
  const v = window.__editorView;
  const read = () => {
    const b = document.querySelector('.cm-selectionBackground');
    return b ? getComputedStyle(b).backgroundColor : null;
  };
  const focused = { focused: v.hasFocus, bg: read() };
  v.contentDOM.blur();
  await new Promise((ok) => requestAnimationFrame(() => requestAnimationFrame(ok)));
  const blurred = { focused: v.hasFocus, bg: read() };
  v.contentDOM.focus();
  await new Promise((ok) => requestAnimationFrame(() => requestAnimationFrame(ok)));
  const refocused = { focused: v.hasFocus, bg: read() };
  return { focused, blurred, refocused };
})()
