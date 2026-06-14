import { contextBridge, ipcRenderer } from 'electron';

contextBridge.exposeInMainWorld('onlyStickiesHost', {
  emit(message) {
    ipcRenderer.send('editor:message', message);
  },
  sampleMessages: [
    { type: 'ready' },
    { type: 'change', text: '' },
  ],
});
