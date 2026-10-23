// 暗色外观下：正文色、纸色、选区色的实际计算值。
(async () => {
  const body = getComputedStyle(document.body);
  const editor = document.querySelector('.cm-content');
  const line = document.querySelector('.cm-line');
  const band = document.querySelector('.cm-selectionBackground');
  const fat = document.querySelector('.cm-fat-cursor');
  const panel = document.querySelector('.cm-panels');
  return {
    dark: matchMedia('(prefers-color-scheme: dark)').matches,
    bodyColor: body.color,
    bodyBg: body.backgroundColor,
    editorColor: editor ? getComputedStyle(editor).color : null,
    lineColor: line ? getComputedStyle(line).color : null,
    bandBg: band ? getComputedStyle(band).backgroundColor : null,
    fatBg: fat ? getComputedStyle(fat).backgroundColor : null,
    panelBg: panel ? getComputedStyle(panel).backgroundColor : null,
  };
})()
