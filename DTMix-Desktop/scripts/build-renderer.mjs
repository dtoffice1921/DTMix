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
  target: "chrome130",
  format: "iife",
  outfile: path.join(outDir, "app.js"),
});

fs.copyFileSync(
  path.join(root, "src", "renderer", "index.html"),
  path.join(outDir, "index.html")
);
fs.copyFileSync(
  path.join(root, "src", "renderer", "styles.css"),
  path.join(outDir, "styles.css")
);
