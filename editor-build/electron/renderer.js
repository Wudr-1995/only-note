const sample = `# Heading

> quote
>
> next quote

\`inline code\`

\`\`\`python
import pathlib
print(pathlib.Path.cwd())
\`\`\`
`;

const EDITOR_MODES = Object.freeze({
  live: 'live',
  source: 'source',
});
const electronHost = window.onlyStickiesHost;
const host = {
  emit(type, payload = {}) {
    const message = { type, ...payload };
    electronHost?.emit(message);
    console.log('[editor]', message);
  },
};

window.__editorBoot(document.getElementById('editor'), sample, {
  host,
  platform: 'browser',
  mode: EDITOR_MODES.live,
});
const controller = window.__editorController;

const liveButton = document.getElementById('live');
const sourceButton = document.getElementById('source');

function setPressed(mode) {
  liveButton.setAttribute('aria-pressed', mode === EDITOR_MODES.live ? 'true' : 'false');
  sourceButton.setAttribute('aria-pressed', mode === EDITOR_MODES.source ? 'true' : 'false');
}

liveButton.addEventListener('click', () => {
  controller.setMode(EDITOR_MODES.live);
  setPressed(EDITOR_MODES.live);
});

sourceButton.addEventListener('click', () => {
  controller.setMode(EDITOR_MODES.source);
  setPressed(EDITOR_MODES.source);
});

document.getElementById('sample').addEventListener('click', () => {
  controller.setText(sample);
});

function hasText(selector, text) {
  return [...document.querySelectorAll(selector)].some((node) => (
    node.textContent || ''
  ).includes(text));
}

function runSmokeChecks() {
  controller.view.dispatch({ selection: { anchor: controller.view.state.doc.length } });

  const checks = [
    {
      name: 'heading renders as live preview',
      pass: hasText('.cm-heading-1', 'Heading'),
    },
    {
      name: 'blockquote renders with blockquote class',
      pass: hasText('.cm-blockquote', 'quote') && hasText('.cm-blockquote', 'next quote'),
    },
    {
      name: 'inline code hides markers and keeps code styling',
      pass: hasText('.cm-inline-code', 'inline code') && !document.body.textContent.includes('`inline code`'),
    },
    {
      name: 'fenced code hides opening fence and language',
      pass: hasText('.cm-code-block', 'import pathlib')
        && !document.body.textContent.includes('```python'),
    },
    {
      name: 'fenced code block rows share block styling',
      pass: document.querySelectorAll('.cm-code-block').length >= 2,
    },
    {
      name: 'fenced code highlights Python keyword',
      pass: hasText('.cm-code-keyword', 'import'),
    },
  ];

  controller.setMode(EDITOR_MODES.source);
  checks.push({
    name: 'source mode reveals markdown syntax',
    pass: document.body.textContent.includes('```python')
      && document.body.textContent.includes('`inline code`'),
  });

  controller.setMode(EDITOR_MODES.live);
  checks.push({
    name: 'live mode restores rendered syntax hiding',
    pass: !document.body.textContent.includes('```python')
      && hasText('.cm-code-keyword', 'import'),
  });

  const failed = checks.filter((check) => !check.pass);
  return {
    ok: failed.length === 0,
    checks,
    failed: failed.map((check) => check.name),
  };
}

if (new URLSearchParams(window.location.search).get('smoke') === '1') {
  requestAnimationFrame(() => {
    requestAnimationFrame(() => {
      electronHost?.smokeResult(runSmokeChecks());
    });
  });
}
