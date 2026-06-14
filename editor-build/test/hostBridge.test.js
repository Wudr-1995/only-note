import test from 'node:test';
import assert from 'node:assert/strict';
import { createHostBridge } from '../src/hostBridge.js';

test('createHostBridge posts structured messages through a supplied postMessage function', () => {
  const messages = [];
  const host = createHostBridge({
    postMessage: (message) => messages.push(message),
  });

  host.emit('ready');
  host.emit('change', { text: 'hello' });
  host.emit('log', { text: 'debug' });

  assert.deepEqual(messages, [
    { type: 'ready' },
    { type: 'change', text: 'hello' },
    { type: 'log', text: 'debug' },
  ]);
});

test('createHostBridge is safe when no postMessage function exists', () => {
  const host = createHostBridge();

  assert.doesNotThrow(() => {
    host.emit('error', { text: 'not connected' });
  });
});
