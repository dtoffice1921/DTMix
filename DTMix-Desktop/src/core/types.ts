export type QuestionType = "multipleChoice" | "trueFalse" | "shortAnswer" | "essay";

export interface ImportedQuestionDraft {
  id: string;
  number: number;
  part: string;
  type: QuestionType;
  stem: string;
  options: string[];
  assertions: string[];
  answerText: string;
  mediaFileNames: string[];
  sourcePart: string;
  sourceOrderInPart: number;
  hasContentEdits: boolean;
  hasStemEdits: boolean;
}

export interface ImportedExamInfo {
  school: string;
  group: string;
  title: string;
  subject: string;
  grade: string;
  academicYear: string;
  durationMinutes: string;
}

export interface WordImportResult {
  paragraphs: string[];
  drafts: ImportedQuestionDraft[];
  info: ImportedExamInfo;
}

export interface MixedQuestion {
  id: string;
  sourceDraftID?: string;
  sourceNumber: number;
  number: number;
  part: string;
  type: QuestionType;
  stem: string;
  options: string[];
  assertions: string[];
  answerText: string;
  sourceOptionIndices: number[];
  sourceAssertionIndices: number[];
  sourcePart: string;
  sourceOrderInPart: number;
  hasContentEdits: boolean;
  hasStemEdits: boolean;
}

export interface MixedVariant {
  id: string;
  code: number;
  questions: MixedQuestion[];
}

export type DocxPageFitMode = "fit4A4Pages" | "preserveTemplate";

export interface DocxLayoutProfile {
  fontSizePt: number;
  lineSpacing240: number;
  stemBeforeTwips: number;
  stemAfterTwips: number;
  optionBeforeTwips: number;
  optionAfterTwips: number;
  partHeaderBeforeTwips: number;
  partHeaderAfterTwips: number;
  marginTopTwips: number;
  marginBottomTwips: number;
  marginLeftTwips: number;
  marginRightTwips: number;
  headerTwips: number;
  footerTwips: number;
  overrideMargins: boolean;
  forceUniformFontSize: boolean;
  /** Leaves out the empty paragraphs inside questions. */
  dropsBlankParagraphs?: boolean;
}

export interface DocxExportLayoutSummary {
  layoutMode: DocxPageFitMode;
  chosenFontSizePt: number;
  variantEstimatedPages: Array<{ code: number; pages: number }>;
  chosenProfile: DocxLayoutProfile;
}

export interface ExamExportInfo {
  title: string;
  school: string;
  group: string;
  subject: string;
  grade: string;
  academicYear: string;
  durationMinutes: string;
  pageFitMode: DocxPageFitMode;
}

export function getDraftWarning(draft: ImportedQuestionDraft): string | null {
  switch (draft.type) {
    case "multipleChoice":
      if (draft.options.length !== 4) return "Cần kiểm tra số phương án";
      return draft.answerText.trim() === "" ? "Chưa có đáp án" : null;
    case "trueFalse":
      if (draft.assertions.length !== 4) return "Cần kiểm tra đủ bốn mệnh đề";
      return draft.answerText.trim() === "" ? "Chưa có đáp án" : null;
    case "shortAnswer":
      return draft.answerText.trim() === "" ? "Chưa có đáp án" : null;
    case "essay":
      return null;
  }
}

export interface ReleaseAsset {
  name: string;
  downloadUrl: string;
  size: number;
}

export interface UpdateCheckResult {
  currentVersion: string;
  latestVersion: string;
  tagName: string;
  hasUpdate: boolean;
  releaseUrl: string;
  releaseNotes: string;
  publishedAt: string | null;
  recommendedAsset: ReleaseAsset | null;
  assets: ReleaseAsset[];
}

export interface UpdateDownloadProgress {
  stage: "downloading" | "installing" | "completed";
  receivedBytes: number;
  totalBytes: number;
  percent: number;
  message: string;
}

export interface UpdateInstallResult {
  mode: "installing" | "downloaded" | "opened";
  filePath?: string;
  message: string;
}
