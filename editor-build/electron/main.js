import { app, BrowserWindow, ipcMain } from 'electron';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const isSmokeRun = process.env.ONLY_STICKIES_ELECTRON_SMOKE === '1';

function createWindow() {
  const win = new BrowserWindow({
    width: 760,
    height: 560,
    minWidth: 420,
    minHeight: 320,
    title: 'only-stickies Electron Spike',
    backgroundColor: '#fff9c8',
    webPreferences: {
      preload: join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });

  win.loadFile(join(__dirname, 'index.html'));

  if (isSmokeRun) {
    win.webContents.once('did-finish-load', () => {
      app.quit();
    });
  } else {
    win.webContents.openDevTools({ mode: 'detach' });
  }
}

ipcMain.on('editor:message', (_event, message) => {
  console.log('[editor]', message);
});

app.whenReady().then(() => {
  createWindow();

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) {
      createWindow();
    }
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') {
    app.quit();
  }
});
