import { createEditor } from '../src/boot.js';
import { createHostBridge } from '../src/hostBridge.js';
import { EDITOR_MODES } from '../src/modes.js';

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

const electronHost = window.onlyStickiesHost;
const host = createHostBridge({
  postMessage: (message) => {
    electronHost?.emit(message);
    console.log('[editor]', message);
  },
});

const controller = createEditor(document.getElementById('editor'), sample, {
  host,
  platform: 'browser',
  mode: EDITOR_MODES.live,
});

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
