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

  win.loadFile(join(__dirname, 'index.html'), isSmokeRun ? { query: { smoke: '1' } } : {});

  if (isSmokeRun) {
    win.webContents.on('console-message', (_event, _level, message) => {
      console.log('[electron-console]', message);
    });
    win.webContents.on('did-fail-load', (_event, _code, description) => {
      console.error('[electron-smoke] FAIL load failed', description);
      app.exit(1);
    });
    win.webContents.on('render-process-gone', (_event, details) => {
      console.error('[electron-smoke] FAIL renderer gone', details);
      app.exit(1);
    });

    const timeout = setTimeout(() => {
      console.error('[electron-smoke] FAIL timed out waiting for renderer checks');
      app.exit(1);
    }, 5000);

    ipcMain.once('editor:smoke-result', (_event, result) => {
      clearTimeout(timeout);
      if (result?.ok) {
        console.log('[electron-smoke] PASS');
        app.exit(0);
      } else {
        console.error('[electron-smoke] FAIL', result?.failed ?? result);
        app.exit(1);
      }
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
