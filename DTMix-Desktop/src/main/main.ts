import { app, BrowserWindow, dialog, ipcMain, Menu, net, shell } from "electron";
import { execFileSync, spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import JSZip from "jszip";
import { makeVariants } from "../core/mixingEngine";
import { exportPackageWithReport } from "../core/mixerExportService";
import type {
  ExamExportInfo,
  ImportedQuestionDraft,
  MixedVariant,
  ReleaseAsset,
  UpdateDownloadProgress,
  UpdateInstallResult,
} from "../core/types";
import { checkForUpdates, downloadFileWithProgress } from "../core/updateService";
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
              {
                label: "Kiểm tra cập nhật...",
                click: () => {
                  if (mainWindow && !mainWindow.isDestroyed()) {
                    mainWindow.webContents.send("dtmix:trigger-check-update");
                  }
                },
              },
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
        {
          label: "Kiểm tra cập nhật...",
          click: () => {
            if (mainWindow && !mainWindow.isDestroyed()) {
              mainWindow.webContents.send("dtmix:trigger-check-update");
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

  ipcMain.handle("dtmix:open-external", async (_event, rawUrl: string) => {
    const parsed = new URL(rawUrl);
    if (parsed.protocol !== "https:") {
      throw new Error("Chỉ cho phép mở liên kết HTTPS an toàn.");
    }
    await shell.openExternal(parsed.toString());
  });

  ipcMain.handle("dtmix:get-app-version", () => {
    return app.getVersion();
  });

  const electronFetch = ((input: Parameters<typeof fetch>[0], init?: Parameters<typeof fetch>[1]) =>
    net.fetch(input as string, init as Parameters<typeof net.fetch>[1])) as unknown as typeof fetch;

  ipcMain.handle("dtmix:check-updates", async () => {
    return checkForUpdates({
      currentVersion: app.getVersion(),
      isPortableWin: Boolean(process.env.PORTABLE_EXECUTABLE_FILE),
      fetchImpl: electronFetch,
    });
  });

  ipcMain.handle(
    "dtmix:install-update",
    async (
      _event,
      params: { asset: ReleaseAsset; saveOnly?: boolean }
    ): Promise<UpdateInstallResult> => {
      const { asset, saveOnly } = params;
      const parsedUrl = new URL(asset.downloadUrl);
      const allowedHosts = new Set([
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
      ]);
      if (parsedUrl.protocol !== "https:" || !allowedHosts.has(parsedUrl.hostname)) {
        throw new Error("Nguồn tải bản cập nhật không hợp lệ.");
      }

      const safeFileName = path.basename(asset.name || "DTMix-Update");
      const sendProgress = (payload: UpdateDownloadProgress) => {
        if (mainWindow && !mainWindow.isDestroyed()) {
          mainWindow.webContents.send("dtmix:update-progress", payload);
        }
      };

      const targetDir = saveOnly
        ? app.getPath("downloads")
        : path.join(app.getPath("temp"), "dtmix-updates");
      const downloadedPath = path.join(targetDir, safeFileName);

      sendProgress({
        stage: "downloading",
        receivedBytes: 0,
        totalBytes: asset.size || 0,
        percent: 0,
        message: `Đang tải ${safeFileName}...`,
      });

      await downloadFileWithProgress({
        url: parsedUrl.toString(),
        destinationPath: downloadedPath,
        expectedSize: asset.size,
        fetchImpl: electronFetch,
        onProgress: (prog) => {
          sendProgress({
            stage: "downloading",
            receivedBytes: prog.receivedBytes,
            totalBytes: prog.totalBytes,
            percent: prog.percent,
            message: `Đang tải ${safeFileName} (${prog.percent}%)...`,
          });
        },
      });

      if (saveOnly) {
        shell.showItemInFolder(downloadedPath);
        sendProgress({
          stage: "completed",
          receivedBytes: asset.size || 1,
          totalBytes: asset.size || 1,
          percent: 100,
          message: "Đã tải tệp về thư mục Downloads.",
        });
        return {
          mode: "downloaded",
          filePath: downloadedPath,
          message: `Đã tải ${safeFileName} về thư mục Downloads.`,
        };
      }

      sendProgress({
        stage: "installing",
        receivedBytes: asset.size || 1,
        totalBytes: asset.size || 1,
        percent: 100,
        message: "Đang chuẩn bị cài đặt phiên bản mới...",
      });

      if (process.platform === "win32") {
        const portableTarget = process.env.PORTABLE_EXECUTABLE_FILE;
        const isSetupExe = /(?:setup|installer)/i.test(safeFileName);

        if (portableTarget && !isSetupExe) {
          const batchPath = path.join(targetDir, "apply-portable-update.cmd");
          const batchScript = [
            "@echo off",
            "ping 127.0.0.1 -n 3 > nul",
            'move /y "%DTMIX_SRC%" "%DTMIX_DST%" > nul 2>&1',
            "if errorlevel 1 (",
            '  start "" "%DTMIX_SRC%"',
            ") else (",
            '  start "" "%DTMIX_DST%"',
            ")",
            'del "%~f0" > nul 2>&1',
          ].join("\r\n");
          await fs.promises.writeFile(batchPath, batchScript, "utf8");
          const child = spawn("cmd.exe", ["/c", batchPath], {
            detached: true,
            stdio: "ignore",
            env: {
              ...process.env,
              DTMIX_SRC: downloadedPath,
              DTMIX_DST: portableTarget,
            },
          });
          child.unref();
          setTimeout(() => app.quit(), 400);
          return {
            mode: "installing",
            filePath: downloadedPath,
            message: "Đang cập nhật bản Portable và khởi động lại DTMix...",
          };
        }

        const child = spawn(downloadedPath, [], {
          detached: true,
          stdio: "ignore",
        });
        child.unref();
        setTimeout(() => app.quit(), 400);
        return {
          mode: "installing",
          filePath: downloadedPath,
          message: "Đang mở trình cài đặt DTMix phiên bản mới...",
        };
      }

      if (process.platform === "darwin") {
        const extractDir = path.join(targetDir, "extracted");
        await fs.promises.rm(extractDir, { recursive: true, force: true });
        await fs.promises.mkdir(extractDir, { recursive: true });
        if (/\.zip$/i.test(downloadedPath)) {
          execFileSync("/usr/bin/ditto", ["-x", "-k", downloadedPath, extractDir]);
        }

        const extractedEntries = await fs.promises.readdir(extractDir);
        const appName = extractedEntries.find((e) => /\.app$/i.test(e));
        const extractedAppPath = appName ? path.join(extractDir, appName) : null;

        if (extractedAppPath) {
          try {
            execFileSync("/usr/bin/xattr", ["-dr", "com.apple.quarantine", extractedAppPath]);
          } catch {
            // Quarantine attribute may not exist
          }
        }

        const currentAppPath = app.isPackaged
          ? path.resolve(process.execPath, "../../..")
          : null;
        const canReplaceInPlace =
          Boolean(
            extractedAppPath &&
              currentAppPath &&
              currentAppPath.endsWith(".app") &&
              !currentAppPath.startsWith("/Volumes/") &&
              !currentAppPath.includes("AppTranslocation")
          ) &&
          (() => {
            try {
              fs.accessSync(path.dirname(currentAppPath!), fs.constants.W_OK);
              return true;
            } catch {
              return false;
            }
          })();

        if (canReplaceInPlace && extractedAppPath && currentAppPath) {
          const scriptPath = path.join(targetDir, "apply-mac-update.sh");
          const shellScript = [
            "#!/bin/sh",
            'TRIES=0',
            'while kill -0 "$DTMIX_PID" 2>/dev/null && [ "$TRIES" -lt 30 ]; do',
            "  sleep 0.5",
            "  TRIES=$((TRIES + 1))",
            "done",
            'rm -rf "$DTMIX_DST"',
            'mv "$DTMIX_SRC" "$DTMIX_DST"',
            '/usr/bin/xattr -dr com.apple.quarantine "$DTMIX_DST" 2>/dev/null || true',
            '/usr/bin/open -n "$DTMIX_DST"',
            'rm -f "$0"',
          ].join("\n");
          await fs.promises.writeFile(scriptPath, shellScript, { mode: 0o755 });
          const child = spawn("/bin/sh", [scriptPath], {
            detached: true,
            stdio: "ignore",
            env: {
              ...process.env,
              DTMIX_PID: String(process.pid),
              DTMIX_SRC: extractedAppPath,
              DTMIX_DST: currentAppPath,
            },
          });
          child.unref();
          setTimeout(() => app.quit(), 400);
          return {
            mode: "installing",
            filePath: currentAppPath,
            message: "Đang thay thế ứng dụng bằng phiên bản mới và mở lại DTMix...",
          };
        }

        // Dev mode or read-only location: copy to Downloads and reveal in Finder
        const downloadsCopy = path.join(app.getPath("downloads"), safeFileName);
        if (downloadedPath !== downloadsCopy) {
          await fs.promises.copyFile(downloadedPath, downloadsCopy);
        }
        shell.showItemInFolder(downloadsCopy);
        return {
          mode: "downloaded",
          filePath: downloadsCopy,
          message: `Đã tải ${safeFileName} về thư mục Downloads. Giải nén và kéo vào Applications để cập nhật.`,
        };
      }

      shell.showItemInFolder(downloadedPath);
      return {
        mode: "downloaded",
        filePath: downloadedPath,
        message: `Đã tải ${safeFileName}.`,
      };
    }
  );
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
