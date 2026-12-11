import esbuild from "esbuild";
import path from "node:path";
import fs from "node:fs";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, "..");
const outDir = path.join(root, "dist", "renderer");
fs.mkdirSync(outDir, { recursive: true });

await esbuild.build({
  entryPoints: [path.join(root, "src", "renderer", "app.ts")],
  bundle: true,
  platform: "browser",
  // Oldest engines DTMix supports: WebView2 (Windows 10/11) and WebKit from
  // Safari 16.4 (macOS 11+ kept up to date), the first with RegExp lookbehind.
  target: ["chrome105", "safari16.4"],
  format: "iife",
  outfile: path.join(outDir, "app.js"),
  // sax only uses Node's "stream" for its optional streaming API, inside a
  // try/catch; leave it unresolved in the browser bundle.
  external: ["stream"],
  minify: true,
  legalComments: "none",
});

fs.copyFileSync(
  path.join(root, "src", "renderer", "index.html"),
  path.join(outDir, "index.html")
);
for (const file of ["styles.css", "compat.js"]) {
  fs.copyFileSync(path.join(root, "src", "renderer", file), path.join(outDir, file));
}
