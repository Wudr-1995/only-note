// 记录选区 marker 到底什么时候被画出来，以及 rAF 有没有在跑。
(async () => {
  const t0 = performance.now();
  let rafCount = 0;
  const rafTimes = [];
  (function loop() {
    rafCount++;
    rafTimes.push(Math.round(performance.now() - t0));
    requestAnimationFrame(loop);
  })();

  const marks = [];
  let firstSeen = null;
  await new Promise((done) => {
    const started = performance.now();
    const timer = setInterval(() => {
      const n = document.querySelectorAll('.cm-selectionBackground').length;
      const state = document.querySelector('.cm-scroller')?.classList.contains('cm-vimMode');
      const sel = window.__editorView?.state.selection?.main;
      marks.push({
        t: Math.round(performance.now() - started),
        bg: n,
        vimMode: !!state,
        sel: sel ? sel.from + '-' + sel.to : null,
      });
      if (n > 0 && firstSeen === null) firstSeen = Math.round(performance.now() - started);
      if (performance.now() - started > 2000) { clearInterval(timer); done(); }
    }, 50);
  });

  const marker = document.querySelector('.cm-selectionBackground');
  return {
    rafCount,
    rafFirstFew: rafTimes.slice(0, 5),
    firstSeenAtMs: firstSeen,
    markerStyle: marker
      ? {
          inline: marker.getAttribute('style'),
          computedBg: getComputedStyle(marker).backgroundColor,
          opacity: getComputedStyle(marker).opacity,
          visibility: getComputedStyle(marker).visibility,
          zIndex: getComputedStyle(marker).zIndex,
          rect: (() => { const r = marker.getBoundingClientRect(); return [Math.round(r.left), Math.round(r.top), Math.round(r.width), Math.round(r.height)]; })(),
        }
      : null,
    timeline: marks.filter((m, i) => i === 0 || m.bg !== marks[i - 1].bg || i === marks.length - 1),
  };
})()
