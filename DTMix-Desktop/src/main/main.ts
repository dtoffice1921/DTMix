import { app, BrowserWindow, dialog, ipcMain, Menu, shell } from "electron";
import fs from "node:fs";
import path from "node:path";
import JSZip from "jszip";
import { makeVariants } from "../core/mixingEngine";
import { exportPackageWithReport } from "../core/mixerExportService";
import type {
  ExamExportInfo,
  ImportedQuestionDraft,
  MixedVariant,
} from "../core/types";
import {
  extractMultipleChoiceOptions,
  hasMultipleQuestions,
  parseDocxBuffer,
  parseDocxFile,
  splitIfMultiple,
} from "../core/wordImportService";

let mainWindow: BrowserWindow | null = null;
let pendingDocxPath: string | null = extractDocxArg(process.argv);

function extractDocxArg(argv: string[]): string | null {
  for (const arg of argv.slice(1)) {
    if (!arg || arg.startsWith("-")) continue;
    if (/\.docx$/i.test(arg) && fs.existsSync(arg)) {
      return path.resolve(arg);
    }
  }
  return null;
}

function forwardDocxPathToWindow(filePath: string): void {
  pendingDocxPath = filePath;
  if (mainWindow && !mainWindow.isDestroyed()) {
    if (mainWindow.isMinimized()) mainWindow.restore();
    mainWindow.focus();
    mainWindow.webContents.send("dtmix:open-docx-path", filePath);
  }
}

function createWindow(): void {
  const win = new BrowserWindow({
    width: 1240,
    height: 820,
    minWidth: 980,
    minHeight: 640,
    title: "DTMix",
    backgroundColor: "#f7f5f5",
    show: false,
    webPreferences: {
      preload: path.join(__dirname, "../preload/preload.js"),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false,
    },
  });

  mainWindow = win;
  win.once("ready-to-show", () => {
    win.show();
  });

  win.on("closed", () => {
    if (mainWindow === win) {
      mainWindow = null;
    }
  });

  const htmlPath = path.join(__dirname, "../renderer/index.html");
  void win.loadFile(htmlPath);
}

function buildApplicationMenu(): void {
  const isMac = process.platform === "darwin";
  const template: Electron.MenuItemConstructorOptions[] = [
    ...(isMac
      ? [
          {
            label: "DTMix",
            submenu: [
              { role: "about" as const, label: "Giới thiệu DTMix" },
              { type: "separator" as const },
              { role: "hide" as const, label: "Ẩn DTMix" },
              { role: "hideOthers" as const, label: "Ẩn các cửa sổ khác" },
              { role: "unhide" as const, label: "Hiện tất cả" },
              { type: "separator" as const },
              { role: "quit" as const, label: "Thoát DTMix" },
            ],
          },
        ]
      : []),
    {
      label: "Tệp",
      submenu: [
        {
          label: "Mở đề Word (.docx)...",
          accelerator: "CmdOrCtrl+O",
          click: () => {
            if (mainWindow && !mainWindow.isDestroyed()) {
              mainWindow.webContents.send("dtmix:trigger-open");
            }
          },
        },
        { type: "separator" },
        isMac
          ? { role: "close", label: "Đóng cửa sổ" }
          : { role: "quit", label: "Thoát" },
      ],
    },
    {
      label: "Chỉnh sửa",
      submenu: [
        { role: "undo", label: "Hoàn tác" },
        { role: "redo", label: "Làm lại" },
        { type: "separator" },
        { role: "cut", label: "Cắt" },
        { role: "copy", label: "Sao chép" },
        { role: "paste", label: "Dán" },
        { role: "selectAll", label: "Chọn tất cả" },
      ],
    },
    {
      label: "Hiển thị",
      submenu: [
        { role: "reload", label: "Tải lại giao diện" },
        { role: "toggleDevTools", label: "Công cụ kiểm tra (DevTools)" },
        { type: "separator" },
        { role: "resetZoom", label: "Thu phóng mặc định" },
        { role: "zoomIn", label: "Phóng to" },
        { role: "zoomOut", label: "Thu nhỏ" },
      ],
    },
  ];
  Menu.setApplicationMenu(Menu.buildFromTemplate(template));
}

function registerIpcHandlers(): void {
  ipcMain.handle("dtmix:get-initial-docx", () => {
    const filePath = pendingDocxPath;
    pendingDocxPath = null;
    return filePath;
  });

  ipcMain.handle("dtmix:choose-docx", async () => {
    const options: Electron.OpenDialogOptions = {
      title: "Chọn đề Word (.docx)",
      properties: ["openFile"],
      filters: [{ name: "Tài liệu Word (.docx)", extensions: ["docx"] }],
    };
    const result = mainWindow
      ? await dialog.showOpenDialog(mainWindow, options)
      : await dialog.showOpenDialog(options);
    if (result.canceled || result.filePaths.length === 0) {
      return null;
    }
    const filePath = result.filePaths[0];
    return {
      filePath,
      fileName: path.basename(filePath),
    };
  });

  ipcMain.handle("dtmix:parse-docx-file", async (_event, filePath: string) => {
    return parseDocxFile(filePath);
  });

  ipcMain.handle(
    "dtmix:parse-docx-buffer",
    async (_event, bytes: Uint8Array, fileName: string) => {
      const buffer = Buffer.from(bytes);
      return parseDocxBuffer(buffer, fileName);
    }
  );

  ipcMain.handle(
    "dtmix:make-variants",
    async (
      _event,
      params: {
        drafts: ImportedQuestionDraft[];
        startCode: number;
        count: number;
        keepPartOrder: boolean;
        rules: Record<string, number>;
      }
    ) => {
      return makeVariants(
        params.drafts,
        params.startCode,
        params.count,
        params.keepPartOrder,
        params.rules
      );
    }
  );

  ipcMain.handle(
    "dtmix:split-question",
    async (_event, draft: ImportedQuestionDraft) => {
      return splitIfMultiple(draft);
    }
  );

  ipcMain.handle(
    "dtmix:has-multiple",
    async (_event, draft: ImportedQuestionDraft) => {
      return hasMultipleQuestions(draft);
    }
  );

  ipcMain.handle("dtmix:extract-mc-options", async (_event, text: string) => {
    const extracted = extractMultipleChoiceOptions(text, []);
    return extracted.map((e) => e.fullOption);
  });

  ipcMain.handle(
    "dtmix:export-package",
    async (
      _event,
      params: {
        variants: MixedVariant[];
        sourceName: string;
        sourceFilePath: string | null;
        info: ExamExportInfo;
      }
    ) => {
      const baseName =
        path.basename(params.sourceName || "DeThi", path.extname(params.sourceName || "")) ||
        "DeThi";
      const defaultPath = params.sourceFilePath
        ? path.join(path.dirname(params.sourceFilePath), `${baseName}_TNMaker.zip`)
        : path.join(app.getPath("documents"), `${baseName}_TNMaker.zip`);

      const saveOptions: Electron.SaveDialogOptions = {
        title: "Lưu gói đề thi TNMaker (.zip)",
        defaultPath,
        filters: [{ name: "Gói đề thi ZIP", extensions: ["zip"] }],
      };
      const saveResult = mainWindow
        ? await dialog.showSaveDialog(mainWindow, saveOptions)
        : await dialog.showSaveDialog(saveOptions);

      if (saveResult.canceled || !saveResult.filePath) {
        return { canceled: true };
      }

      const exported = await exportPackageWithReport({
        variants: params.variants,
        sourceName: params.sourceName,
        sourceFilePath: params.sourceFilePath,
        info: params.info,
        destinationZipPath: saveResult.filePath,
      });

      let entries: string[] = [];
      try {
        const zipData = await fs.promises.readFile(exported.outputPath);
        const zip = await JSZip.loadAsync(zipData);
        entries = Object.keys(zip.files).sort();
      } catch {
        entries = [];
      }

      return {
        canceled: false,
        outputPath: exported.outputPath,
        summary: exported.summary,
        entries,
      };
    }
  );

  ipcMain.handle("dtmix:open-path", async (_event, targetPath: string) => {
    return shell.openPath(targetPath);
  });

  ipcMain.handle("dtmix:show-in-folder", async (_event, targetPath: string) => {
    shell.showItemInFolder(targetPath);
  });
}

const gotLock = app.requestSingleInstanceLock();
if (!gotLock) {
  app.quit();
} else {
  app.on("second-instance", (_event, argv) => {
    const fileArg = extractDocxArg(argv);
    if (fileArg) {
      forwardDocxPathToWindow(fileArg);
    } else if (mainWindow && !mainWindow.isDestroyed()) {
      if (mainWindow.isMinimized()) mainWindow.restore();
      mainWindow.focus();
    }
  });

  app.on("open-file", (event, filePath) => {
    event.preventDefault();
    if (/\.docx$/i.test(filePath) && fs.existsSync(filePath)) {
      forwardDocxPathToWindow(filePath);
    }
  });

  void app.whenReady().then(() => {
    buildApplicationMenu();
    registerIpcHandlers();
    createWindow();

    app.on("activate", () => {
      if (BrowserWindow.getAllWindows().length === 0) {
        createWindow();
      }
    });
  });

  app.on("window-all-closed", () => {
    if (process.platform !== "darwin") {
      app.quit();
    }
  });
}
