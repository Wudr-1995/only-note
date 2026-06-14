import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';

const __dirname = dirname(fileURLToPath(import.meta.url));
const editorCss = readFileSync(
  resolve(__dirname, '../../only-stickies/Editor/Resources/editor.css'),
  'utf8',
);

test('code block spans fill the line so multi-line blocks render continuously', () => {
  const match = editorCss.match(/\.sticky-editor \.cm-code-block\s*\{([^}]+)\}/);

  assert.notEqual(match, null);
  assert.match(match[1], /display:\s*inline-block;/);
  assert.match(match[1], /width:\s*100%;/);
  assert.match(match[1], /box-sizing:\s*border-box;/);
});
