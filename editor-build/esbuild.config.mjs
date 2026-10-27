import * as esbuild from 'esbuild';
import { fileURLToPath } from 'url';
import { dirname, resolve } from 'path';

const __dirname = dirname(fileURLToPath(import.meta.url));

// 输出位置可以由外面指定。
//
// **为什么需要这个：** 项目在 `~/Documents` 下（带 `com.apple.macl`，
// App Management 保护），从那儿启动 esbuild 的服务进程会挂死 ——
// bundle 能写出来，但进程不退出，构建就一直等着。搬到临时目录就正常
// （实测 33ms vs 无限期挂起）。所以构建脚本会在临时目录里跑，
// 用这个变量把产物落在临时目录，再拷回项目里。
const outfile = process.env.EDITOR_OUTFILE
  ? resolve(process.env.EDITOR_OUTFILE)
  : resolve(__dirname, '..', 'only-stickies', 'Editor', 'Resources', 'codemirror.bundle.js');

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
