const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('onlyStickiesHost', {
  emit(message) {
    ipcRenderer.send('editor:message', message);
  },
  smokeResult(result) {
    ipcRenderer.send('editor:smoke-result', result);
  },
  sampleMessages: [
    { type: 'ready' },
    { type: 'change', text: '' },
  ],
});
