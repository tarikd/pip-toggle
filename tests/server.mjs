// Static server with Range support (WebKit will not play mp4 without it).
import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { join, basename } from "node:path";
const pages = join(import.meta.dirname, "pages");
createServer((req, res) => {
  let body;
  try { body = readFileSync(join(pages, basename(req.url.split("?")[0]))); }
  catch { res.writeHead(404).end(); return; }
  const type = req.url.includes(".mp4") ? "video/mp4" : "text/html; charset=utf-8";
  const range = /bytes=(\d+)-(\d*)/.exec(req.headers.range ?? "");
  if (!range) { res.writeHead(200, { "Content-Type": type, "Content-Length": body.length, "Accept-Ranges": "bytes" }).end(body); return; }
  const start = +range[1], end = range[2] ? Math.min(+range[2], body.length - 1) : body.length - 1;
  res.writeHead(206, { "Content-Type": type, "Content-Length": end - start + 1, "Accept-Ranges": "bytes",
    "Content-Range": `bytes ${start}-${end}/${body.length}` }).end(body.subarray(start, end + 1));
}).listen(8765, () => console.log("ready"));
