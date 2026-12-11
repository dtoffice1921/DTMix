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
