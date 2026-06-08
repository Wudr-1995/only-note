import * as esbuild from 'esbuild';
import { fileURLToPath } from 'url';
import { dirname, resolve } from 'path';

const __dirname = dirname(fileURLToPath(import.meta.url));
const outfile = resolve(__dirname, '..', 'only-stickies', 'Editor', 'Resources', 'codemirror.bundle.js');

await esbuild.build({
  entryPoints: [resolve(__dirname, 'src', 'editor.js')],
  bundle: true,
  minify: true,
  sourcemap: true,
  target: 'es2020',
  format: 'iife',
  outfile,
  logLevel: 'info',
});

console.log('Built', outfile);
