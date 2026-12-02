import { contextBridge, ipcRenderer, webUtils } from "electron";
import type {
  DocxExportLayoutSummary,
  ExamExportInfo,
  ImportedQuestionDraft,
  MixedVariant,
  ReleaseAsset,
  UpdateCheckResult,
  UpdateDownloadProgress,
  UpdateInstallResult,
  WordImportResult,
} from "../core/types";

export interface ExportPackageResponse {
  canceled: boolean;
  outputPath?: string;
  summary?: DocxExportLayoutSummary;
  entries?: string[];
  error?: string;
}

export interface DtmixAPI {
  chooseDocxFile(): Promise<{ filePath: string; fileName: string } | null>;
  parseDocxFile(filePath: string): Promise<WordImportResult>;
  parseDocxBuffer(bytes: Uint8Array, fileName: string): Promise<WordImportResult>;
  makeVariants(params: {
    drafts: ImportedQuestionDraft[];
    startCode: number;
    count: number;
    keepPartOrder: boolean;
    rules: Record<string, number>;
  }): Promise<MixedVariant[]>;
  splitQuestion(
    draft: ImportedQuestionDraft
  ): Promise<[ImportedQuestionDraft, ImportedQuestionDraft] | null>;
  hasMultipleQuestions(draft: ImportedQuestionDraft): Promise<boolean>;
  extractMultipleChoiceOptions(text: string): Promise<string[]>;
  exportPackage(params: {
    variants: MixedVariant[];
    sourceName: string;
    sourceFilePath: string | null;
    info: ExamExportInfo;
  }): Promise<ExportPackageResponse>;
  openPath(targetPath: string): Promise<string>;
  showItemInFolder(targetPath: string): Promise<void>;
  openExternalUrl(url: string): Promise<void>;
  getAppVersion(): Promise<string>;
  checkForUpdates(): Promise<UpdateCheckResult>;
  installUpdate(params: {
    asset: ReleaseAsset;
    saveOnly?: boolean;
  }): Promise<UpdateInstallResult>;
  onUpdateProgress(callback: (progress: UpdateDownloadProgress) => void): () => void;
  onTriggerCheckUpdate(callback: () => void): () => void;
  getPathForFile(file: File): string | null;
  getInitialDocxPath(): Promise<string | null>;
  onOpenDocxPath(callback: (filePath: string) => void): () => void;
  onTriggerOpen(callback: () => void): () => void;
}

const api: DtmixAPI = {
  chooseDocxFile: () => ipcRenderer.invoke("dtmix:choose-docx"),
  parseDocxFile: (filePath) => ipcRenderer.invoke("dtmix:parse-docx-file", filePath),
  parseDocxBuffer: (bytes, fileName) =>
    ipcRenderer.invoke("dtmix:parse-docx-buffer", bytes, fileName),
  makeVariants: (params) => ipcRenderer.invoke("dtmix:make-variants", params),
  splitQuestion: (draft) => ipcRenderer.invoke("dtmix:split-question", draft),
  hasMultipleQuestions: (draft) => ipcRenderer.invoke("dtmix:has-multiple", draft),
  extractMultipleChoiceOptions: (text) =>
    ipcRenderer.invoke("dtmix:extract-mc-options", text),
  exportPackage: (params) => ipcRenderer.invoke("dtmix:export-package", params),
  openPath: (targetPath) => ipcRenderer.invoke("dtmix:open-path", targetPath),
  showItemInFolder: (targetPath) =>
    ipcRenderer.invoke("dtmix:show-in-folder", targetPath),
  openExternalUrl: (url) => ipcRenderer.invoke("dtmix:open-external", url),
  getAppVersion: () => ipcRenderer.invoke("dtmix:get-app-version"),
  checkForUpdates: () => ipcRenderer.invoke("dtmix:check-updates"),
  installUpdate: (params) => ipcRenderer.invoke("dtmix:install-update", params),
  onUpdateProgress: (callback) => {
    const listener = (
      _event: Electron.IpcRendererEvent,
      progress: UpdateDownloadProgress
    ) => {
      callback(progress);
    };
    ipcRenderer.on("dtmix:update-progress", listener);
    return () => {
      ipcRenderer.removeListener("dtmix:update-progress", listener);
    };
  },
  onTriggerCheckUpdate: (callback) => {
    const listener = () => callback();
    ipcRenderer.on("dtmix:trigger-check-update", listener);
    return () => {
      ipcRenderer.removeListener("dtmix:trigger-check-update", listener);
    };
  },
  getPathForFile: (file) => {
    try {
      const resolved = webUtils.getPathForFile(file);
      return resolved && resolved.length > 0 ? resolved : null;
    } catch {
      return null;
    }
  },
  getInitialDocxPath: () => ipcRenderer.invoke("dtmix:get-initial-docx"),
  onOpenDocxPath: (callback) => {
    const listener = (_event: Electron.IpcRendererEvent, filePath: string) => {
      callback(filePath);
    };
    ipcRenderer.on("dtmix:open-docx-path", listener);
    return () => {
      ipcRenderer.removeListener("dtmix:open-docx-path", listener);
    };
  },
  onTriggerOpen: (callback) => {
    const listener = () => callback();
    ipcRenderer.on("dtmix:trigger-open", listener);
    return () => {
      ipcRenderer.removeListener("dtmix:trigger-open", listener);
    };
  },
};

contextBridge.exposeInMainWorld("dtmix", api);
