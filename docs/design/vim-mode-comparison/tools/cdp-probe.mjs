#!/usr/bin/env node
// 用 Chrome DevTools Protocol 在真实浏览器里跑一段 JS，把返回值打出来。
// 用来查"到底渲染成什么样"，比截图读字快得多，也不依赖截图的裁剪范围。
//
// 用法：
//   node cdp-probe.mjs <页面文件> [--root <静态根目录>] [--expr <js 文件>] [--wait <毫秒>]
//
// --expr 的文件内容会被当作表达式求值（可 await），返回值按 JSON 打印。
// 不给 --expr 时，默认打印页面标题和 location。
import { spawn } from "node:child_process";
import { createServer } from "node:http";
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync } from "node:fs";
import { dirname, extname, join, resolve } from "node:path";
import { tmpdir } from "node:os";

const argv = process.argv.slice(2);
const target = argv.find((a) => !a.startsWith("--"));
if (!target) {
  console.error("用法: node cdp-probe.mjs <页面文件> [--root <目录>] [--expr <js 文件>] [--wait <毫秒>]");
  process.exit(1);
}
const opt = { root: dirname(resolve(target)), expr: null, wait: 900 };
for (let i = 0; i < argv.length; i++) {
  if (argv[i] === "--root") opt.root = resolve(argv[++i]);
  else if (argv[i] === "--expr") opt.expr = resolve(argv[++i]);
  else if (argv[i] === "--wait") opt.wait = Number(argv[++i]);
  else if (argv[i] === "--dark") opt.dark = true;
}

const MIME = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".png": "image/png",
  ".svg": "image/svg+xml",
  ".map": "application/json; charset=utf-8",
};

const server = createServer((req, res) => {
  const path = decodeURIComponent((req.url || "/").split("?")[0]);
  const file = join(opt.root, path === "/" ? "index.html" : path);
  if (!file.startsWith(opt.root) || !existsSync(file) || !statSync(file).isFile()) {
    res.writeHead(404).end("not found");
    return;
  }
  res.writeHead(200, { "content-type": MIME[extname(file)] || "application/octet-stream" });
  res.end(readFileSync(file));
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const port = server.address().port;

const profile = mkdtempSync(join(tmpdir(), "cdp-probe-"));
const chrome = spawn(
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  ["--headless=new", "--enable-unsafe-swiftshader", "--remote-debugging-port=0", `--user-data-dir=${profile}`,
   "--no-first-run", "--no-default-browser-check", "--disable-extensions", "--disable-background-networking"],
  { stdio: ["ignore", "ignore", "pipe"] },
);
const wsUrl = await new Promise((ok, bad) => {
  const timer = setTimeout(() => bad(new Error("Chrome 启动超时")), 20000);
  chrome.stderr.on("data", (buf) => {
    const m = /DevTools listening on (ws:\/\/\S+)/.exec(buf.toString());
    if (m) { clearTimeout(timer); ok(m[1]); }
  });
  chrome.once("error", (e) => { clearTimeout(timer); bad(e); });
  chrome.once("exit", (code) => { clearTimeout(timer); bad(new Error(`Chrome 退出，code=${code}`)); });
});

const ws = new WebSocket(wsUrl);
await new Promise((ok, bad) => {
  ws.addEventListener("open", ok, { once: true });
  ws.addEventListener("error", bad, { once: true });
});

let seq = 0;
const pending = new Map();
ws.onmessage = (ev) => {
  const msg = JSON.parse(ev.data);
  if (msg.id && pending.has(msg.id)) {
    const { ok, bad } = pending.get(msg.id);
    pending.delete(msg.id);
    msg.error ? bad(new Error(JSON.stringify(msg.error))) : ok(msg.result);
  }
};
function cdp(method, params = {}, sessionId) {
  const id = ++seq;
  return new Promise((ok, bad) => {
    pending.set(id, { ok, bad });
    ws.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
  });
}

const { targetId } = await cdp("Target.createTarget", { url: "about:blank" });
const { sessionId } = await cdp("Target.attachToTarget", { targetId, flatten: true });
await cdp("Page.enable", {}, sessionId);
await cdp("Runtime.enable", {}, sessionId);
if (opt.dark) {
  await cdp("Emulation.setEmulatedMedia", {
    features: [{ name: "prefers-color-scheme", value: "dark" }],
  }, sessionId);
}

const url = target.startsWith("http") ? target : `http://127.0.0.1:${port}/${target.replace(/^\//, "")}`;
await cdp("Page.navigate", { url }, sessionId);
await new Promise((ok) => setTimeout(ok, opt.wait));

const expression = opt.expr
  ? readFileSync(opt.expr, "utf8")
  : "({ title: document.title, url: location.href })";
const result = await cdp("Runtime.evaluate", {
  expression: `(async () => { return (${expression}); })()`,
  awaitPromise: true,
  returnByValue: true,
}, sessionId);

if (result.exceptionDetails) {
  console.error("表达式抛错:", JSON.stringify(result.exceptionDetails.exception ?? result.exceptionDetails, null, 2));
  process.exitCode = 1;
} else {
  console.log(JSON.stringify(result.result.value, null, 2));
}

ws.close();
chrome.kill("SIGKILL");
server.close();
rmSync(profile, { recursive: true, force: true });
process.exit(process.exitCode ?? 0);
