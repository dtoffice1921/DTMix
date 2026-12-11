/**
 * Implements `window.dtmix` on top of Tauri. Word parsing, mixing and export
 * run here in the webview; the Rust side only handles native dialogs, file
 * I/O, opening files/folders, menus and downloading updates.
 */
import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { getCurrentWebview } from "@tauri-apps/api/webview";
import { makeVariants } from "../core/mixingEngine";
import { buildExportPackage } from "../core/mixerExportService";
import type {
  ReleaseAsset,
  UpdateDownloadProgress,
  UpdateInstallResult,
  WordImportResult,
} from "../core/types";
import { checkForUpdates } from "../core/updateService";
import {
  extractMultipleChoiceOptions,
  hasMultipleQuestions,
  parseDocxBuffer,
  splitIfMultiple,
} from "../core/wordImportService";
import type { DtmixAPI, ExportPackageResponse } from "./bridgeTypes";

interface AppInfo {
  version: string;
  platform: string;
  arch: string;
  portable: boolean;
}

let appInfoPromise: Promise<AppInfo> | null = null;
function appInfo(): Promise<AppInfo> {
  appInfoPromise ??= invoke<AppInfo>("app_info");
  return appInfoPromise;
}

function fileNameOf(filePath: string): string {
  return filePath.split(/[\\/]/).pop() ?? filePath;
}

async function readDocx(filePath: string): Promise<Uint8Array> {
  const data = await invoke<ArrayBuffer>("read_docx", { path: filePath });
  return new Uint8Array(data);
}

// The Word file most recently parsed from memory (e.g. a drop without a
// filesystem path). Export uses it as the layout template when no path exists.
let lastBufferSource: Uint8Array | null = null;

/** Runs the GitHub request in Rust, so the webview needs no network access. */
const rustFetch = (async (input: Parameters<typeof fetch>[0]) => {
  const url = typeof input === "string" ? input : input instanceof URL ? input.href : input.url;
  const res = await invoke<{ status: number; body: string }>("fetch_release_info", { url });
  return new Response(res.status === 204 ? null : res.body, { status: res.status });
}) as typeof fetch;

const DROPZONE_SELECTOR = "#welcome-dropzone, #workspace-dropzone";
function setDragHighlight(active: boolean): void {
  document.querySelectorAll(DROPZONE_SELECTOR).forEach((el) => {
    el.classList.toggle("drag-over", active);
  });
}

const openDocxCallbacks = new Set<(filePath: string) => void>();
function deliverDocxPath(filePath: string): void {
  if (!/\.docx$/i.test(filePath)) return;
  openDocxCallbacks.forEach((cb) => cb(filePath));
}

// Native drag & drop gives real file paths; HTML5 drops of files are ignored
// so a dropped file is never loaded twice.
void getCurrentWebview().onDragDropEvent((event) => {
  const payload = event.payload;
  if (payload.type === "enter" || payload.type === "over") {
    setDragHighlight(true);
  } else if (payload.type === "leave") {
    setDragHighlight(false);
  } else if (payload.type === "drop") {
    setDragHighlight(false);
    const docx = payload.paths.find((p) => /\.docx$/i.test(p));
    if (docx) deliverDocxPath(docx);
  }
});
window.addEventListener(
  "drop",
  (e) => {
    if (e.dataTransfer?.types?.includes("Files")) {
      e.preventDefault();
      e.stopImmediatePropagation();
    }
  },
  true
);

// Files opened from Finder/Explorer or passed to a second instance.
async function takePendingDocx(): Promise<string | null> {
  return invoke<string | null>("take_pending_docx");
}
void listen("dtmix://pending-docx", async () => {
  const filePath = await takePendingDocx();
  if (filePath) deliverDocxPath(filePath);
});

const api: DtmixAPI = {
  async chooseDocxFile() {
    const filePath = await invoke<string | null>("choose_docx");
    return filePath ? { filePath, fileName: fileNameOf(filePath) } : null;
  },

  async parseDocxFile(filePath): Promise<WordImportResult> {
    const bytes = await readDocx(filePath);
    const result = await parseDocxBuffer(bytes, fileNameOf(filePath));
    lastBufferSource = null;
    return result;
  },

  async parseDocxBuffer(bytes, fileName) {
    const result = await parseDocxBuffer(bytes, fileName);
    lastBufferSource = bytes;
    return result;
  },

  async makeVariants(params) {
    return makeVariants(params.drafts, params.startCode, params.count, params.keepPartOrder, params.rules);
  },

  async splitQuestion(draft) {
    return splitIfMultiple(draft);
  },

  async hasMultipleQuestions(draft) {
    return hasMultipleQuestions(draft);
  },

  async extractMultipleChoiceOptions(text) {
    return extractMultipleChoiceOptions(text, []).map((e) => e.fullOption);
  },

  async exportPackage(params): Promise<ExportPackageResponse> {
    const outputPath = await invoke<string | null>("choose_export_zip", {
      sourceName: params.sourceName || "DeThi",
      sourcePath: params.sourceFilePath,
    });
    if (!outputPath) return { canceled: true };

    let sourceBytes: Uint8Array | null = null;
    if (params.sourceFilePath) {
      try {
        sourceBytes = await readDocx(params.sourceFilePath);
      } catch {
        sourceBytes = null; // file moved or deleted: fall back to a plain layout
      }
    } else {
      sourceBytes = lastBufferSource;
    }

    const built = await buildExportPackage({
      variants: params.variants,
      sourceBytes,
      info: params.info,
    });
    await invoke("write_export_zip", built.zip, {
      headers: { "x-dtmix-path": encodeURIComponent(outputPath) },
    });
    return {
      canceled: false,
      outputPath,
      summary: built.summary,
      entries: built.entries,
    };
  },

  async openPath(targetPath) {
    await invoke("open_path", { path: targetPath });
    return "";
  },

  async showItemInFolder(targetPath) {
    await invoke("reveal_path", { path: targetPath });
  },

  async openExternalUrl(url) {
    await invoke("open_external_url", { url });
  },

  async getAppVersion() {
    return (await appInfo()).version;
  },

  async checkForUpdates() {
    const info = await appInfo();
    return checkForUpdates({
      currentVersion: info.version,
      platform: info.platform,
      arch: info.arch,
      isPortableWin: info.portable,
      fetchImpl: rustFetch,
    });
  },

  async installUpdate(params: { asset: ReleaseAsset; saveOnly?: boolean }): Promise<UpdateInstallResult> {
    return invoke<UpdateInstallResult>("install_update", {
      name: params.asset.name,
      url: params.asset.downloadUrl,
      size: params.asset.size,
      saveOnly: Boolean(params.saveOnly),
    });
  },

  onUpdateProgress(callback) {
    const unlisten = listen<UpdateDownloadProgress>("dtmix://update-progress", (e) => callback(e.payload));
    return () => void unlisten.then((fn) => fn());
  },

  onTriggerCheckUpdate(callback) {
    const unlisten = listen("dtmix://menu-check-update", () => callback());
    return () => void unlisten.then((fn) => fn());
  },

  getPathForFile() {
    return null;
  },

  getInitialDocxPath() {
    return takePendingDocx();
  },

  onOpenDocxPath(callback) {
    openDocxCallbacks.add(callback);
    return () => openDocxCallbacks.delete(callback);
  },

  onTriggerOpen(callback) {
    const unlisten = listen("dtmix://menu-open", () => callback());
    return () => void unlisten.then((fn) => fn());
  },
};

window.dtmix = api;
