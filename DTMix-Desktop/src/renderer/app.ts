import "./tauriBridge";
import type { DtmixAPI, ExportPackageResponse } from "./bridgeTypes";
import {
  getDraftWarning,
  type DocxExportLayoutSummary,
  type ExamExportInfo,
  type ImportedExamInfo,
  type ImportedQuestionDraft,
  type MixedVariant,
  type QuestionType,
  type ReleaseAsset,
  type UpdateCheckResult,
  type UpdateDownloadProgress,
} from "../core/types";

declare global {
  interface Window {
    dtmix: DtmixAPI;
  }
}

interface LastExportState {
  outputPath: string;
  fileName: string;
  summary: DocxExportLayoutSummary;
  entries: string[];
}

interface AppState {
  activeTab: "mix" | "guide";
  sourceName: string;
  sourceFilePath: string | null;
  drafts: ImportedQuestionDraft[];
  variants: MixedVariant[];
  multipleDraftIds: Set<string>;
  showWarningsOnly: boolean;
  filterPart: string;

  // Exam metadata
  examTitle: string;
  schoolName: string;
  groupName: string;
  subjectName: string;
  gradeName: string;
  academicYear: string;
  durationText: string;

  // Mixing settings
  codeStart: number;
  codeCount: number;
  keepPartOrder: boolean;
  fitFourA4Pages: boolean;
  rules: Record<string, number>;

  // Modals & UI feedback
  busyMessage: string | null;
  errorMessage: string | null;
  editingDraft: ImportedQuestionDraft | null;
  editingMultipleWarning: boolean;
  exportModal: LastExportState | null;
  lastExport: LastExportState | null;

  // App updates
  appVersion: string;
  updateChecking: boolean;
  updateModalOpen: boolean;
  updateResult: UpdateCheckResult | null;
  updateError: string | null;
  updateProgress: UpdateDownloadProgress | null;
  updateDoneMessage: string | null;
}

const DEFAULT_INFO: ImportedExamInfo = {
  school: "TRƯỜNG THCS VÀ THPT PHÚ TÂN",
  group: "TỔ LÝ - TIN",
  title: "ĐỀ KIỂM TRA THƯỜNG XUYÊN LẦN 1",
  subject: "Vật lí",
  grade: "",
  academicYear: "2026 – 2027",
  durationMinutes: "45",
};

const MIX_RULE_OPTIONS = [
  { value: 0, label: "0 · Giữ nguyên" },
  { value: 1, label: "1 · Chỉ xáo câu hỏi" },
  { value: 2, label: "2 · Chỉ xáo đáp án" },
  { value: 3, label: "3 · Xáo cả câu & đáp án" },
];

const QUESTION_TYPE_LABELS: Record<QuestionType, string> = {
  multipleChoice: "Trắc nghiệm",
  trueFalse: "Đúng/Sai",
  shortAnswer: "Trả lời ngắn",
  essay: "Tự luận",
};

const state: AppState = {
  activeTab: "mix",
  sourceName: "",
  sourceFilePath: null,
  drafts: [],
  variants: [],
  multipleDraftIds: new Set<string>(),
  showWarningsOnly: false,
  filterPart: "ALL",

  examTitle: DEFAULT_INFO.title,
  schoolName: DEFAULT_INFO.school,
  groupName: DEFAULT_INFO.group,
  subjectName: DEFAULT_INFO.subject,
  gradeName: DEFAULT_INFO.grade,
  academicYear: DEFAULT_INFO.academicYear,
  durationText: DEFAULT_INFO.durationMinutes,

  codeStart: 1201,
  codeCount: 4,
  keepPartOrder: true,
  fitFourA4Pages: true,
  rules: {
    "Phần I": 3,
    "Phần II": 3,
    "Phần III": 3,
    "Phần IV": 3,
  },

  busyMessage: null,
  errorMessage: null,
  editingDraft: null,
  editingMultipleWarning: false,
  exportModal: null,
  lastExport: null,

  appVersion: "2.0.1",
  updateChecking: false,
  updateModalOpen: false,
  updateResult: null,
  updateError: null,
  updateProgress: null,
  updateDoneMessage: null,
};

function escapeHtml(text: string): string {
  return text
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function optionLetterAt(index: number): string {
  return String.fromCharCode(65 + index);
}

function assertionLetterAt(index: number): string {
  return String.fromCharCode(97 + index);
}

function currentExportInfo(): ExamExportInfo {
  return {
    title: state.examTitle.trim() || DEFAULT_INFO.title,
    school: state.schoolName.trim() || DEFAULT_INFO.school,
    group: state.groupName.trim() || DEFAULT_INFO.group,
    subject: state.subjectName.trim() || DEFAULT_INFO.subject,
    grade: state.gradeName.trim(),
    academicYear: state.academicYear.trim() || DEFAULT_INFO.academicYear,
    durationMinutes: state.durationText.trim() || DEFAULT_INFO.durationMinutes,
    pageFitMode: state.fitFourA4Pages ? "fit4A4Pages" : "preserveTemplate",
  };
}

function detectedExamSummary(): string {
  const counts: Record<QuestionType, number> = {
    multipleChoice: 0,
    trueFalse: 0,
    shortAnswer: 0,
    essay: 0,
  };
  for (const d of state.drafts) {
    counts[d.type]++;
  }
  if (
    counts.multipleChoice === 0 &&
    counts.trueFalse === 0 &&
    counts.shortAnswer === 0 &&
    counts.essay > 0
  ) {
    return `Tự nhận diện: Đề tự luận (${counts.essay} câu)`;
  }
  const parts: string[] = [];
  if (counts.multipleChoice > 0) parts.push(`${counts.multipleChoice} TN`);
  if (counts.trueFalse > 0) parts.push(`${counts.trueFalse} Đ/S`);
  if (counts.shortAnswer > 0) parts.push(`${counts.shortAnswer} TLN`);
  if (counts.essay > 0) parts.push(`${counts.essay} Tự luận`);
  return `Tự nhận diện: ${parts.join(" · ") || "Chưa có câu hỏi"}`;
}

function configureDefaultRulesFromDrafts(): void {
  const part3Drafts = state.drafts.filter((d) => d.part === "Phần III");
  const allEssayPart3 =
    part3Drafts.length > 0 && part3Drafts.every((d) => d.type === "essay");
  const hasAnyNonEssay = state.drafts.some((d) => d.type !== "essay");
  state.rules = {
    "Phần I": hasAnyNonEssay ? 3 : 0,
    "Phần II": 3,
    "Phần III": allEssayPart3 ? 0 : 3,
    "Phần IV": 3,
  };
}

async function refreshMultipleQuestionFlags(): Promise<void> {
  const flags = new Set<string>();
  await Promise.all(
    state.drafts.map(async (draft) => {
      try {
        if (await window.dtmix.hasMultipleQuestions(draft)) {
          flags.add(draft.id);
        }
      } catch {
        // Ignore single check errors
      }
    })
  );
  state.multipleDraftIds = flags;
}

function applyImportResult(
  fileName: string,
  filePath: string | null,
  result: { drafts: ImportedQuestionDraft[]; info: ImportedExamInfo }
): void {
  state.sourceName = fileName;
  state.sourceFilePath = filePath;
  state.drafts = result.drafts;
  state.variants = [];
  state.lastExport = null;
  state.exportModal = null;
  state.showWarningsOnly = false;
  state.filterPart = "ALL";
  state.errorMessage = null;

  state.examTitle = result.info.title || DEFAULT_INFO.title;
  state.schoolName = result.info.school || DEFAULT_INFO.school;
  state.groupName = result.info.group || DEFAULT_INFO.group;
  state.subjectName = result.info.subject || DEFAULT_INFO.subject;
  state.gradeName = result.info.grade || "";
  state.academicYear = result.info.academicYear || DEFAULT_INFO.academicYear;
  state.durationText = result.info.durationMinutes || DEFAULT_INFO.durationMinutes;

  configureDefaultRulesFromDrafts();
}

async function loadDocxFromPath(filePath: string): Promise<void> {
  if (/\.doc$/i.test(filePath)) {
    state.errorMessage =
      "Tệp .doc (Word 97-2003) chưa được hỗ trợ trực tiếp. Vui lòng mở bằng Word và chọn Lưu dưới dạng (.docx).";
    render();
    return;
  }
  state.busyMessage = "Đang đọc và phân tích đề Word...";
  state.errorMessage = null;
  render();
  try {
    const result = await window.dtmix.parseDocxFile(filePath);
    const fileName = filePath.split(/[\\/]/).pop() || "de-thi.docx";
    applyImportResult(fileName, filePath, result);
    await refreshMultipleQuestionFlags();
  } catch (err) {
    state.errorMessage = `Không thể đọc file Word: ${
      err instanceof Error ? err.message : String(err)
    }`;
  } finally {
    state.busyMessage = null;
    render();
  }
}

async function loadDocxFromFileObject(file: File): Promise<void> {
  const lower = file.name.toLowerCase();
  if (lower.endsWith(".doc")) {
    state.errorMessage =
      "Tệp .doc (Word 97-2003) chưa được hỗ trợ trực tiếp. Vui lòng mở bằng Word và chọn Lưu dưới dạng (.docx).";
    render();
    return;
  }
  if (!lower.endsWith(".docx")) {
    state.errorMessage = "Vui lòng chọn tệp đề Word có định dạng .docx.";
    render();
    return;
  }

  const droppedPath = window.dtmix.getPathForFile(file);
  if (droppedPath) {
    await loadDocxFromPath(droppedPath);
    return;
  }

  state.busyMessage = "Đang đọc dữ liệu đề Word...";
  state.errorMessage = null;
  render();
  try {
    const arrayBuffer = await file.arrayBuffer();
    const result = await window.dtmix.parseDocxBuffer(
      new Uint8Array(arrayBuffer),
      file.name
    );
    applyImportResult(file.name, null, result);
    await refreshMultipleQuestionFlags();
  } catch (err) {
    state.errorMessage = `Không thể đọc file Word: ${
      err instanceof Error ? err.message : String(err)
    }`;
  } finally {
    state.busyMessage = null;
    render();
  }
}

async function chooseAndLoadDocx(): Promise<void> {
  try {
    const picked = await window.dtmix.chooseDocxFile();
    if (!picked) return;
    await loadDocxFromPath(picked.filePath);
  } catch (err) {
    state.errorMessage = `Lỗi khi mở hộp thoại chọn tệp: ${
      err instanceof Error ? err.message : String(err)
    }`;
    render();
  }
}

async function reloadCurrentDocx(): Promise<void> {
  if (!state.sourceFilePath) return;
  await loadDocxFromPath(state.sourceFilePath);
}

/**
 * Sync edits from a single modified draft into already-generated variants
 * while preserving the shuffled question/option/assertion order.
 */
function syncDraftIntoVariantsInPlace(updated: ImportedQuestionDraft): void {
  if (state.variants.length === 0) return;

  for (const variant of state.variants) {
    for (const q of variant.questions) {
      if (
        q.sourceDraftID !== updated.id &&
        !(q.sourceNumber === updated.number && q.sourcePart === updated.part)
      ) {
        continue;
      }

      q.type = updated.type;
      q.stem = updated.stem;
      q.hasContentEdits = updated.hasContentEdits;
      q.hasStemEdits = updated.hasStemEdits;

      if (updated.type === "multipleChoice") {
        const optionCount = updated.options.length;
        const canPreserveOrder =
          q.sourceOptionIndices.length === optionCount &&
          q.sourceOptionIndices.every((idx) => idx >= 0 && idx < optionCount);

        const order = canPreserveOrder
          ? q.sourceOptionIndices
          : updated.options.map((_, i) => i);
        q.sourceOptionIndices = order;
        q.options = order.map((srcIdx, newIdx) => {
          const content = updated.options[srcIdx]
            .trim()
            .replace(/^[A-Za-z]\s*[.):]\s*/, "");
          return `${optionLetterAt(newIdx)}. ${content}`;
        });

        const origKey = updated.answerText.trim().toUpperCase();
        const origIdx = origKey.length === 1 ? origKey.charCodeAt(0) - 65 : -1;
        const newPos = order.indexOf(origIdx);
        q.answerText = newPos >= 0 ? optionLetterAt(newPos) : updated.answerText;
      } else if (updated.type === "trueFalse") {
        const assertionCount = updated.assertions.length;
        const canPreserveOrder =
          q.sourceAssertionIndices.length === assertionCount &&
          q.sourceAssertionIndices.every((idx) => idx >= 0 && idx < assertionCount);

        const order = canPreserveOrder
          ? q.sourceAssertionIndices
          : updated.assertions.map((_, i) => i);
        q.sourceAssertionIndices = order;
        q.assertions = order.map((srcIdx, newIdx) => {
          const content = updated.assertions[srcIdx]
            .trim()
            .replace(/^[A-Za-z]\s*[.):]\s*/, "");
          return `${assertionLetterAt(newIdx)}) ${content}`;
        });

        const origTrueSet = new Set(
          updated.answerText
            .split(",")
            .map((s) => s.trim().toLowerCase())
            .filter(Boolean)
        );
        q.answerText = order
          .map((srcIdx, newIdx) => {
            const origLbl = assertionLetterAt(srcIdx);
            return origTrueSet.has(origLbl) ? assertionLetterAt(newIdx) : null;
          })
          .filter((x): x is string => x !== null)
          .join(", ");
      } else {
        q.options = [...updated.options];
        q.assertions = [...updated.assertions];
        q.answerText = updated.answerText;
      }
    }
  }
}

async function generateVariants(): Promise<void> {
  if (state.drafts.length === 0) return;
  state.busyMessage = "Đang trộn đề thi...";
  state.errorMessage = null;
  render();
  try {
    const startCode = Math.max(1, Math.min(9999, Math.floor(state.codeStart) || 1201));
    const count = Math.max(1, Math.min(99, Math.floor(state.codeCount) || 4));
    state.codeStart = startCode;
    state.codeCount = count;
    state.variants = await window.dtmix.makeVariants({
      drafts: state.drafts,
      startCode,
      count,
      keepPartOrder: state.keepPartOrder,
      rules: state.rules,
    });
  } catch (err) {
    state.errorMessage = `Lỗi khi tạo mã đề: ${
      err instanceof Error ? err.message : String(err)
    }`;
  } finally {
    state.busyMessage = null;
    render();
  }
}

async function exportPackage(): Promise<void> {
  if (state.drafts.length === 0) return;
  if (state.variants.length === 0) {
    await generateVariants();
    if (state.variants.length === 0) return;
  }

  state.busyMessage = "Đang xuất gói đề thi Word, Excel và mã QR...";
  state.errorMessage = null;
  render();
  try {
    const response: ExportPackageResponse = await window.dtmix.exportPackage({
      variants: state.variants,
      sourceName: state.sourceName,
      sourceFilePath: state.sourceFilePath,
      info: currentExportInfo(),
    });
    if (response.canceled || !response.outputPath || !response.summary) {
      return;
    }
    const exportRecord: LastExportState = {
      outputPath: response.outputPath,
      fileName: response.outputPath.split(/[\\/]/).pop() || "TNMaker.zip",
      summary: response.summary,
      entries: response.entries || [],
    };
    state.lastExport = exportRecord;
    state.exportModal = exportRecord;
  } catch (err) {
    state.errorMessage = `Không thể xuất gói đề thi: ${
      err instanceof Error ? err.message : String(err)
    }`;
  } finally {
    state.busyMessage = null;
    render();
  }
}

async function splitDraft(draftId: string): Promise<void> {
  const index = state.drafts.findIndex((d) => d.id === draftId);
  if (index < 0) return;
  try {
    const pair = await window.dtmix.splitQuestion(state.drafts[index]);
    if (!pair) return;
    state.drafts.splice(index, 1, pair[0], pair[1]);
    state.variants = [];
    await refreshMultipleQuestionFlags();
    render();
  } catch (err) {
    state.errorMessage = `Không thể tách câu: ${
      err instanceof Error ? err.message : String(err)
    }`;
    render();
  }
}

function getTrueFalseChars(draft: ImportedQuestionDraft): string[] {
  const trueLabels = new Set(
    draft.answerText
      .split(",")
      .map((s) => s.trim().toLowerCase())
      .filter(Boolean)
  );
  const len = Math.max(draft.assertions.length, 4);
  const out: string[] = [];
  for (let i = 0; i < len; i++) {
    out.push(trueLabels.has(assertionLetterAt(i)) ? "Đ" : "S");
  }
  return out;
}

function buildTrueFalseAnswerText(chars: string[]): string {
  const active: string[] = [];
  chars.forEach((val, idx) => {
    if (val === "Đ") {
      active.push(assertionLetterAt(idx));
    }
  });
  return active.join(", ");
}

function openDraftEditor(draftId: string): void {
  const found = state.drafts.find((d) => d.id === draftId);
  if (!found) return;
  state.editingDraft = {
    ...found,
    options: [...found.options],
    assertions: [...found.assertions],
    mediaFileNames: [...found.mediaFileNames],
  };
  state.editingMultipleWarning = state.multipleDraftIds.has(found.id);
  render();
}

function saveDraftEditor(): void {
  const edited = state.editingDraft;
  if (!edited) return;
  const idx = state.drafts.findIndex((d) => d.id === edited.id);
  if (idx < 0) {
    state.editingDraft = null;
    render();
    return;
  }

  const original = state.drafts[idx];
  const stemChanged = original.stem !== edited.stem;
  const contentChanged =
    stemChanged ||
    original.type !== edited.type ||
    original.answerText !== edited.answerText ||
    original.options.join("\n") !== edited.options.join("\n") ||
    original.assertions.join("\n") !== edited.assertions.join("\n");

  edited.hasStemEdits = original.hasStemEdits || stemChanged;
  edited.hasContentEdits = original.hasContentEdits || contentChanged;

  state.drafts[idx] = edited;
  syncDraftIntoVariantsInPlace(edited);
  state.editingDraft = null;
  void refreshMultipleQuestionFlags().then(() => render());
}

function getSortedPresentParts(): string[] {
  const order = ["Phần I", "Phần II", "Phần III", "Phần IV"];
  const seen = new Set(state.drafts.map((d) => d.part));
  const result = order.filter((p) => seen.has(p));
  for (const p of seen) {
    if (!result.includes(p)) result.push(p);
  }
  return result;
}

function formatBytesMB(bytes: number): string {
  if (!bytes || bytes <= 0) return "";
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

async function runCheckForUpdates(silent = false): Promise<void> {
  if (state.updateChecking) return;
  state.updateChecking = true;
  if (!silent) {
    state.updateModalOpen = true;
    state.updateError = null;
    state.updateDoneMessage = null;
    render();
  }
  try {
    const result = await window.dtmix.checkForUpdates();
    state.updateResult = result;
    state.updateError = null;
    if (silent && result.hasUpdate) {
      render();
    }
  } catch (err) {
    if (!silent) {
      state.updateError = err instanceof Error ? err.message : String(err);
    }
  } finally {
    state.updateChecking = false;
    if (!silent) {
      render();
    }
  }
}

async function runInstallUpdate(asset: ReleaseAsset, saveOnly: boolean): Promise<void> {
  if (state.updateProgress) return;
  state.updateError = null;
  state.updateDoneMessage = null;
  state.updateProgress = {
    stage: "downloading",
    receivedBytes: 0,
    totalBytes: asset.size || 0,
    percent: 0,
    message: `Đang chuẩn bị tải ${asset.name}...`,
  };
  render();

  try {
    const res = await window.dtmix.installUpdate({ asset, saveOnly });
    state.updateDoneMessage = res.message;
  } catch (err) {
    state.updateError = err instanceof Error ? err.message : String(err);
  } finally {
    state.updateProgress = null;
    render();
  }
}

function renderUpdateButton(): string {
  if (state.updateChecking && state.updateModalOpen) {
    return `<button class="btn btn-ghost-light btn-sm" id="btn-check-update" disabled>Đang kiểm tra...</button>`;
  }
  if (state.updateResult?.hasUpdate) {
    return `<button class="btn btn-sm update-badge-btn" id="btn-check-update">🔔 Có bản mới v${escapeHtml(
      state.updateResult.latestVersion
    )}</button>`;
  }
  return `<button class="btn btn-ghost-light btn-sm" id="btn-check-update">Cập nhật (v${escapeHtml(
    state.appVersion
  )})</button>`;
}

function renderWelcome(): string {
  const guideModalHtml =
    state.activeTab === "guide"
      ? `
      <div class="card" style="width:100%; max-width:980px;">
        <h3 style="margin:0 0 10px;">Quy ước định dạng đề Word (.docx)</h3>
        <div style="display:grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap:12px;">
          <div class="last-export-card">
            <strong>Phần I – Trắc nghiệm 4 lựa chọn</strong>
            <span>Gạch chân hoặc tô màu đỏ đáp án đúng (ví dụ <u>A.</u> hoặc màu đỏ ở chữ A/nội dung đáp án).</span>
          </div>
          <div class="last-export-card">
            <strong>Phần II – Câu hỏi Đúng / Sai</strong>
            <span>Các ý a), b), c), d). Gạch chân hoặc tô đỏ ký hiệu ý đúng (Đ); ý còn lại là Sai (S).</span>
          </div>
          <div class="last-export-card">
            <strong>Phần III – Trả lời ngắn / Tự luận</strong>
            <span>Hỗ trợ dòng <code>Đáp án: ...</code> hoặc tự nhận diện đề tự luận để giữ nguyên khi trộn.</span>
          </div>
        </div>
      </div>`
      : "";

  const errorHtml = state.errorMessage
    ? `<div class="error-banner">${escapeHtml(state.errorMessage)}</div>`
    : "";

  return `
    <div class="app-shell">
      <header class="top-bar">
        <div class="top-bar-left">
          <div class="brand-mark">DT</div>
          <div>
            <h1 class="brand-title">DTMix – Trộn đề trắc nghiệm</h1>
            <div class="brand-subtitle">Giữ nguyên định dạng Word · MathType · Xuất TNMaker.zip đa nền tảng</div>
          </div>
        </div>
        <div class="top-bar-right">
          <span class="pill-badge">Hoạt động ngoại tuyến · Không cần Internet</span>
          ${renderUpdateButton()}
        </div>
      </header>

      <main class="welcome-body">
        <div class="segmented-tabs">
          <button class="segmented-tab ${state.activeTab === "mix" ? "active" : ""}" data-tab="mix">Trộn đề</button>
          <button class="segmented-tab ${state.activeTab === "guide" ? "active" : ""}" data-tab="guide">Hướng dẫn định dạng</button>
        </div>

        ${errorHtml}

        <div class="welcome-grid">
          <section class="card">
            <div class="dropzone" id="welcome-dropzone">
              <div class="dropzone-icon">W</div>
              <h2>Kéo thả tệp đề .docx vào đây</h2>
              <p>Hỗ trợ đầy đủ công thức Toán/Lý/Hóa (OMML & MathType), hình ảnh, bảng biểu và đáp án gạch chân/tô đỏ.</p>
              <div class="dropzone-actions">
                <button class="btn btn-primary" id="btn-choose-docx">Chọn tệp Word (.docx)</button>
              </div>
            </div>
          </section>

          <section class="card" style="display:flex; flex-direction:column; justify-content:space-between;">
            <div>
              <h3 style="margin:0;">4 bước tạo gói đề thi hoàn chỉnh</h3>
              <ul class="guide-list">
                <li class="guide-step">
                  <span class="guide-num">1</span>
                  <div><strong>Chọn đề Word (.docx):</strong> Tự động phân tách Phần I, II, III, IV và thông tin tiêu đề.</div>
                </li>
                <li class="guide-step">
                  <span class="guide-num">2</span>
                  <div><strong>Kiểm tra nhanh:</strong> Sửa trực tiếp đáp án đúng, tách câu bị dính hoặc chỉnh nội dung ngay trong ứng dụng.</div>
                </li>
                <li class="guide-step">
                  <span class="guide-num">3</span>
                  <div><strong>Thiết lập mã đề:</strong> Chọn mã bắt đầu, số lượng mã đề, tùy chọn dàn 4 trang A4 (13pt → 12pt).</div>
                </li>
                <li class="guide-step">
                  <span class="guide-num">4</span>
                  <div><strong>Xuất gói TNMaker.zip:</strong> Bao gồm đề gộp, từng mã đề Word riêng, file Đáp án.xlsx và mã QR TNMaker.</div>
                </li>
              </ul>

              <div class="notice-box">
                <strong>Lưu ý định dạng cũ (.doc):</strong> Nếu tệp của bạn là <code>.doc</code>, hãy mở bằng Microsoft Word và chọn <em>Lưu dưới dạng (.docx)</em> trước khi nạp vào DTMix.
              </div>
            </div>

            <div class="credit-text">Created by Van Loi Nguyen</div>
          </section>
        </div>

        ${guideModalHtml}
      </main>
    </div>
  `;
}

function renderQuestionCard(draft: ImportedQuestionDraft): string {
  const warning = getDraftWarning(draft);
  const hasMulti = state.multipleDraftIds.has(draft.id);
  const typeBadgeClass =
    draft.type === "trueFalse"
      ? "tf"
      : draft.type === "shortAnswer"
      ? "sa"
      : draft.type === "essay"
      ? "essay"
      : "";

  let answerSection = "";
  if (draft.type === "multipleChoice") {
    const activeKey = draft.answerText.trim().toUpperCase();
    const pills = draft.options
      .map((_, i) => {
        const letter = optionLetterAt(i);
        const isActive = activeKey === letter;
        return `<button class="mc-pill ${isActive ? "active" : ""}" data-mc-pick="${draft.id}" data-letter="${letter}">${letter}</button>`;
      })
      .join("");

    const optionCards = draft.options
      .map((opt, i) => {
        const letter = optionLetterAt(i);
        const isCorrect = activeKey === letter;
        return `<button class="option-item ${isCorrect ? "correct" : ""}" data-mc-pick="${draft.id}" data-letter="${letter}">${escapeHtml(opt)}</button>`;
      })
      .join("");

    answerSection = `
      <div class="mc-quick-bar">
        <span style="font-size:12px; color:var(--ink-muted); font-weight:600;">Đáp án:</span>
        ${pills || '<span style="color:var(--warning); font-size:12px;">Chưa có lựa chọn</span>'}
      </div>
      ${draft.options.length > 0 ? `<div class="options-list">${optionCards}</div>` : ""}
    `;
  } else if (draft.type === "trueFalse") {
    const chars = getTrueFalseChars(draft);
    const rows = draft.assertions
      .map((assertion, i) => {
        const val = chars[i] || "";
        return `
          <div class="assertion-row">
            <div class="assertion-text">${escapeHtml(assertion)}</div>
            <div class="tf-toggle-group">
              <button class="tf-btn ${val === "Đ" ? "active-d" : ""}" data-tf-set="${draft.id}" data-idx="${i}" data-val="Đ">Đ</button>
              <button class="tf-btn ${val === "S" ? "active-s" : ""}" data-tf-set="${draft.id}" data-idx="${i}" data-val="S">S</button>
            </div>
          </div>
        `;
      })
      .join("");
    answerSection = `<div class="assertions-list">${rows}</div>`;
  } else if (draft.type === "shortAnswer") {
    answerSection = `
      <div class="sa-inline">
        <span style="font-size:12px; color:var(--ink-muted); font-weight:600;">Đáp án ngắn:</span>
        <input class="input" data-sa-input="${draft.id}" value="${escapeHtml(draft.answerText)}" placeholder="Nhập đáp án (VD: 12,5)" />
      </div>
    `;
  } else {
    answerSection = `<div style="font-size:12px; color:var(--ink-muted); font-style:italic;">Câu tự luận — giữ nguyên thứ tự và nội dung khi xuất.</div>`;
  }

  return `
    <article class="question-card ${warning ? "has-warning" : ""}">
      <div class="q-header">
        <div class="q-title-row">
          <span class="q-num">Câu ${draft.number}</span>
          <span class="type-badge ${typeBadgeClass}">${QUESTION_TYPE_LABELS[draft.type]}</span>
          ${
            draft.mediaFileNames.length > 0
              ? `<span class="media-badge">${draft.mediaFileNames.length} ảnh/hình</span>`
              : ""
          }
          ${warning ? `<span class="warning-pill">⚠ ${escapeHtml(warning)}</span>` : ""}
        </div>
        <div class="q-actions">
          ${
            hasMulti
              ? `<button class="btn btn-soft btn-xs" data-split-id="${draft.id}">Tách câu</button>`
              : ""
          }
          <button class="btn btn-secondary btn-xs" data-edit-id="${draft.id}">Sửa</button>
        </div>
      </div>

      <div class="q-stem">${escapeHtml(draft.stem || "(Trống)")}</div>
      ${answerSection}
    </article>
  `;
}

function renderWorkspace(): string {
  const parts = getSortedPresentParts();
  const ruleParts = Array.from(new Set(["Phần I", "Phần II", "Phần III", "Phần IV", ...parts]));
  const warningsCount = state.drafts.filter((d) => getDraftWarning(d) !== null).length;

  const variantCodesText =
    state.variants.length > 0
      ? state.variants.map((v) => String(v.code).padStart(3, "0")).join(", ")
      : "";

  const partRuleHtml = ruleParts
    .filter((p) => parts.includes(p) || ["Phần I", "Phần II", "Phần III"].includes(p))
    .map((part) => {
      const currentRule = state.rules[part] ?? 3;
      const optionsHtml = MIX_RULE_OPTIONS.map(
        (opt) =>
          `<option value="${opt.value}" ${currentRule === opt.value ? "selected" : ""}>${opt.label}</option>`
      ).join("");
      return `
        <div class="rule-row">
          <span class="rule-name">${escapeHtml(part)}</span>
          <select class="select" data-rule-part="${escapeHtml(part)}">${optionsHtml}</select>
        </div>
      `;
    })
    .join("");

  const lastExportHtml = state.lastExport
    ? `
      <div class="last-export-card">
        <div><strong>Đã xuất:</strong> ${escapeHtml(state.lastExport.fileName)}</div>
        <div style="color:var(--ink-muted);">Cỡ chữ ${state.lastExport.summary.chosenFontSizePt}pt · ${
          state.lastExport.summary.variantEstimatedPages
            .map((p) => `${String(p.code).padStart(3, "0")}: ~${p.pages}tr`)
            .join(", ")
        }</div>
        <div class="last-export-actions">
          <button class="btn btn-secondary btn-xs" data-show-folder="${escapeHtml(state.lastExport.outputPath)}">Mở thư mục</button>
          <button class="btn btn-soft btn-xs" data-open-path="${escapeHtml(state.lastExport.outputPath)}">Mở file ZIP</button>
        </div>
      </div>
    `
    : "";

  const visibleDrafts = state.drafts.filter((d) => {
    if (state.showWarningsOnly && !getDraftWarning(d)) return false;
    if (state.filterPart !== "ALL" && d.part !== state.filterPart) return false;
    return true;
  });

  const groupedSectionsHtml = parts
    .map((part) => {
      const items = visibleDrafts.filter((d) => d.part === part);
      if (items.length === 0) return "";
      return `
        <section class="part-section">
          <div class="part-heading">
            <span>${escapeHtml(part)}</span>
            <span style="font-size:12px; color:var(--ink-muted); font-weight:600;">${items.length} câu</span>
          </div>
          ${items.map(renderQuestionCard).join("")}
        </section>
      `;
    })
    .join("");

  const partChips = parts
    .map((p) => {
      const count = state.drafts.filter((d) => d.part === p).length;
      return `<button class="btn btn-xs ${
        state.filterPart === p ? "btn-soft" : "btn-secondary"
      }" data-filter-part="${escapeHtml(p)}">${escapeHtml(p)}: ${count}</button>`;
    })
    .join("");

  return `
    <div class="app-shell">
      <header class="top-bar">
        <div class="top-bar-left">
          <div class="brand-mark">DT</div>
          <div>
            <h1 class="brand-title">DTMix – Trộn đề</h1>
            <div class="brand-subtitle">${state.drafts.length} câu hỏi · ${escapeHtml(state.sourceName)}</div>
          </div>
        </div>
        <div class="top-bar-right">
          ${renderUpdateButton()}
          <button class="btn btn-ghost-light btn-sm" id="btn-load-other">Nạp file khác</button>
          <button class="btn btn-white btn-sm" id="btn-export-top">
            ${state.variants.length > 0 ? "Xuất gói đề thi (TNMaker.zip)" : "Tạo & Xuất gói đề thi"}
          </button>
        </div>
      </header>

      <div class="workspace-body">
        <aside class="sidebar">
          <div class="sidebar-section">
            <h2 class="section-title">Thông tin đề</h2>
            <div class="field-group">
              <label class="field-label">Tên kỳ kiểm tra</label>
              <input class="input" data-meta="examTitle" value="${escapeHtml(state.examTitle)}" />
            </div>
            <div class="field-group">
              <label class="field-label">Trường</label>
              <input class="input" data-meta="schoolName" value="${escapeHtml(state.schoolName)}" />
            </div>
            <div class="field-group">
              <label class="field-label">Tổ chuyên môn</label>
              <input class="input" data-meta="groupName" value="${escapeHtml(state.groupName)}" />
            </div>
            <div class="field-row">
              <div class="field-group">
                <label class="field-label">Môn</label>
                <input class="input" data-meta="subjectName" value="${escapeHtml(state.subjectName)}" />
              </div>
              <div class="field-group">
                <label class="field-label">Khối/Lớp</label>
                <input class="input" data-meta="gradeName" value="${escapeHtml(state.gradeName)}" placeholder="VD: 12" />
              </div>
            </div>
            <div class="field-row">
              <div class="field-group">
                <label class="field-label">Năm học</label>
                <input class="input" data-meta="academicYear" value="${escapeHtml(state.academicYear)}" />
              </div>
              <div class="field-group">
                <label class="field-label">Thời gian (phút)</label>
                <input class="input" data-meta="durationText" value="${escapeHtml(state.durationText)}" />
              </div>
            </div>
          </div>

          <div class="sidebar-section">
            <h2 class="section-title">Thiết lập trộn</h2>
            <div class="detect-pill">${escapeHtml(detectedExamSummary())}</div>
            <div class="field-row">
              <div class="field-group">
                <label class="field-label">Mã đề bắt đầu</label>
                <input class="input" type="number" min="1" max="9999" id="input-code-start" value="${state.codeStart}" />
              </div>
              <div class="field-group">
                <label class="field-label">Số mã đề</label>
                <input class="input" type="number" min="1" max="99" id="input-code-count" value="${state.codeCount}" />
              </div>
            </div>

            <label class="checkbox-row">
              <input type="checkbox" id="chk-keep-part-order" ${state.keepPartOrder ? "checked" : ""} />
              <span>Giữ đúng thứ tự Phần I → II → III</span>
            </label>
            <label class="checkbox-row">
              <input type="checkbox" id="chk-fit-a4" ${state.fitFourA4Pages ? "checked" : ""} />
              <span>Tự động dàn 4 trang A4 (13pt → 12pt)</span>
            </label>

            <div style="display:flex; flex-direction:column; gap:6px; margin-top:4px;">
              ${partRuleHtml}
            </div>
          </div>

          <div class="sidebar-section">
            <div class="field-row">
              <button class="btn btn-primary" id="btn-generate-variants">Tạo mã đề</button>
              <button class="btn btn-secondary" id="btn-reload-docx" ${state.sourceFilePath ? "" : "disabled"}>Đọc lại</button>
            </div>

            ${
              state.variants.length > 0
                ? `<div class="variant-status"><strong>Đã tạo ${state.variants.length} mã đề:</strong> ${escapeHtml(variantCodesText)}</div>`
                : `<div style="font-size:12px; color:var(--ink-muted);">Nhấn "Tạo mã đề" để xem trước danh sách mã trước khi xuất.</div>`
            }

            <button class="btn btn-soft btn-block" id="btn-export-sidebar">Xuất gói đề thi (TNMaker.zip)</button>
            ${lastExportHtml}
          </div>
        </aside>

        <main class="preview-pane" id="workspace-dropzone">
          ${state.errorMessage ? `<div class="error-banner">${escapeHtml(state.errorMessage)}</div>` : ""}

          <div class="preview-header-card">
            <div class="stats-row">
              <span class="stat-chip accent">Tổng: ${state.drafts.length} câu</span>
              <button class="btn btn-xs ${
                state.filterPart === "ALL" ? "btn-soft" : "btn-secondary"
              }" data-filter-part="ALL">Tất cả</button>
              ${partChips}
              ${
                warningsCount > 0
                  ? `<button class="btn btn-xs ${
                      state.showWarningsOnly ? "btn-soft" : "btn-secondary"
                    }" id="btn-toggle-warnings">⚠ ${warningsCount} cần kiểm tra</button>`
                  : `<span class="stat-chip" style="color:var(--success); background:var(--success-bg);">✓ Đầy đủ đáp án</span>`
              }
            </div>

            <div class="filter-bar">
              ${
                state.sourceFilePath
                  ? `<button class="btn btn-secondary btn-sm" data-open-path="${escapeHtml(state.sourceFilePath)}">Mở bằng Word</button>`
                  : ""
              }
            </div>
          </div>

          ${
            groupedSectionsHtml ||
            `<div class="card" style="text-align:center; color:var(--ink-muted);">Không có câu hỏi nào khớp bộ lọc hiện tại.</div>`
          }
        </main>
      </div>
    </div>
  `;
}

function renderEditorModal(): string {
  const d = state.editingDraft;
  if (!d) return "";

  let typeSpecificHtml = "";
  if (d.type === "multipleChoice") {
    const activeKey = d.answerText.trim().toUpperCase();
    const rows = d.options
      .map((opt, i) => {
        const letter = optionLetterAt(i);
        return `
          <div class="editor-item-row">
            <button class="mc-pill ${activeKey === letter ? "active" : ""}" data-ed-mc-ans="${letter}" title="Chọn làm đáp án đúng">${letter}</button>
            <input class="input" data-ed-opt="${i}" value="${escapeHtml(opt)}" />
            <button class="btn btn-secondary btn-xs" data-ed-del-opt="${i}">Xoá</button>
          </div>
        `;
      })
      .join("");
    typeSpecificHtml = `
      <div class="field-group">
        <div style="display:flex; align-items:center; justify-content:space-between;">
          <label class="field-label">Các lựa chọn (chọn A/B/C/D làm đáp án đúng)</label>
          <div style="display:flex; gap:6px;">
            <button class="btn btn-soft btn-xs" id="btn-ed-auto-split-mc">Tự động tách A, B, C, D</button>
            <button class="btn btn-secondary btn-xs" id="btn-ed-add-opt">+ Thêm lựa chọn</button>
          </div>
        </div>
        <div style="display:flex; flex-direction:column; gap:6px; margin-top:4px;">
          ${rows}
        </div>
      </div>
    `;
  } else if (d.type === "trueFalse") {
    const chars = getTrueFalseChars(d);
    const rows = d.assertions
      .map((assertion, i) => {
        const val = chars[i] || "";
        return `
          <div class="editor-item-row">
            <input class="input" data-ed-assert="${i}" value="${escapeHtml(assertion)}" />
            <div class="tf-toggle-group">
              <button class="tf-btn ${val === "Đ" ? "active-d" : ""}" data-ed-tf-ans="${i}" data-val="Đ">Đ</button>
              <button class="tf-btn ${val === "S" ? "active-s" : ""}" data-ed-tf-ans="${i}" data-val="S">S</button>
            </div>
            <button class="btn btn-secondary btn-xs" data-ed-del-assert="${i}">Xoá</button>
          </div>
        `;
      })
      .join("");
    typeSpecificHtml = `
      <div class="field-group">
        <div style="display:flex; align-items:center; justify-content:space-between;">
          <label class="field-label">Các ý Đúng / Sai</label>
          <button class="btn btn-secondary btn-xs" id="btn-ed-add-assert">+ Thêm ý</button>
        </div>
        <div style="display:flex; flex-direction:column; gap:6px; margin-top:4px;">
          ${rows}
        </div>
      </div>
    `;
  } else if (d.type === "shortAnswer") {
    typeSpecificHtml = `
      <div class="field-group">
        <label class="field-label">Đáp án trả lời ngắn</label>
        <input class="input" id="ed-sa-answer" value="${escapeHtml(d.answerText)}" />
      </div>
    `;
  }

  return `
    <div class="modal-backdrop" id="editor-backdrop">
      <div class="modal">
        <div class="modal-header">
          <h3>Chỉnh sửa Câu ${d.number} (${escapeHtml(d.part)})</h3>
          <button class="btn btn-secondary btn-xs" id="btn-ed-close">✕</button>
        </div>

        <div class="modal-body">
          <div class="field-row">
            <div class="field-group">
              <label class="field-label">Số thứ tự câu</label>
              <input class="input" type="number" min="1" id="ed-number" value="${d.number}" />
            </div>
            <div class="field-group">
              <label class="field-label">Loại câu hỏi</label>
              <select class="select" id="ed-type">
                <option value="multipleChoice" ${d.type === "multipleChoice" ? "selected" : ""}>Trắc nghiệm 4 lựa chọn</option>
                <option value="trueFalse" ${d.type === "trueFalse" ? "selected" : ""}>Đúng / Sai</option>
                <option value="shortAnswer" ${d.type === "shortAnswer" ? "selected" : ""}>Trả lời ngắn</option>
                <option value="essay" ${d.type === "essay" ? "selected" : ""}>Tự luận</option>
              </select>
            </div>
          </div>

          <div class="field-group">
            <div style="display:flex; align-items:center; justify-content:space-between;">
              <label class="field-label">Nội dung câu dẫn</label>
              ${
                state.editingMultipleWarning
                  ? `<button class="btn btn-soft btn-xs" id="btn-ed-split-stuck">Tách câu bị dính</button>`
                  : ""
              }
            </div>
            <textarea class="textarea" id="ed-stem">${escapeHtml(d.stem)}</textarea>
          </div>

          ${typeSpecificHtml}
        </div>

        <div class="modal-footer">
          <button class="btn btn-secondary" id="btn-ed-cancel">Huỷ</button>
          <button class="btn btn-primary" id="btn-ed-save">Lưu thay đổi</button>
        </div>
      </div>
    </div>
  `;
}

function renderExportModal(): string {
  const modal = state.exportModal;
  if (!modal) return "";

  const overflowPages = modal.summary.variantEstimatedPages.filter((p) => p.pages > 4);
  const overflowHtml =
    overflowPages.length > 0
      ? `<div class="notice-box" style="margin-top:0;">
          <strong>Cảnh báo số trang:</strong> Có ${overflowPages.length} mã đề ước lượng vượt quá 4 trang A4 (${overflowPages
            .map((p) => `Mã ${p.code}: ~${p.pages} trang`)
            .join(", ")}).${
            modal.summary.layoutMode === "fit4A4Pages"
              ? ` Đề quá dài để dàn vừa 4 trang nên được giữ cỡ chữ ${modal.summary.chosenFontSizePt}pt cho dễ đọc.`
              : ""
          } Bạn nên kiểm tra lại trong Word trước khi in.
        </div>`
      : `<div class="variant-status">Tất cả mã đề đều gọn trong ≤ 4 trang A4 (cỡ chữ ${modal.summary.chosenFontSizePt}pt).</div>`;

  const entriesHtml =
    modal.entries.length > 0
      ? `<ul class="zip-entry-list">${modal.entries
          .map((e) => `<li>📄 ${escapeHtml(e)}</li>`)
          .join("")}</ul>`
      : "";

  return `
    <div class="modal-backdrop">
      <div class="modal">
        <div class="modal-header">
          <h3>Xuất gói đề thi thành công</h3>
          <button class="btn btn-secondary btn-xs" id="btn-export-modal-close">✕</button>
        </div>
        <div class="modal-body">
          <div><strong>Tệp đã lưu:</strong> ${escapeHtml(modal.outputPath)}</div>
          ${overflowHtml}
          <div class="field-group">
            <label class="field-label">Danh sách tệp bên trong gói ZIP (${modal.entries.length} tệp)</label>
            ${entriesHtml}
          </div>
        </div>
        <div class="modal-footer">
          <button class="btn btn-secondary" data-show-folder="${escapeHtml(modal.outputPath)}">Mở thư mục</button>
          <button class="btn btn-soft" data-open-path="${escapeHtml(modal.outputPath)}">Mở file ZIP</button>
          <button class="btn btn-primary" id="btn-export-modal-done">Đóng</button>
        </div>
      </div>
    </div>
  `;
}

function attachDropzoneEvents(el: HTMLElement | null): void {
  if (!el) return;
  el.addEventListener("dragover", (e) => {
    e.preventDefault();
    el.classList.add("drag-over");
  });
  el.addEventListener("dragleave", () => {
    el.classList.remove("drag-over");
  });
  el.addEventListener("drop", (e) => {
    e.preventDefault();
    el.classList.remove("drag-over");
    const file = e.dataTransfer?.files?.[0];
    if (file) {
      void loadDocxFromFileObject(file);
    }
  });
}

function bindEvents(): void {
  const root = document.getElementById("app");
  if (!root) return;

  root.querySelectorAll<HTMLElement>("[data-tab]").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.activeTab = btn.dataset.tab === "guide" ? "guide" : "mix";
      render();
    });
  });

  document.getElementById("btn-check-update")?.addEventListener("click", () => {
    void runCheckForUpdates(false);
  });
  document.getElementById("btn-choose-docx")?.addEventListener("click", () => {
    void chooseAndLoadDocx();
  });
  document.getElementById("btn-load-other")?.addEventListener("click", () => {
    void chooseAndLoadDocx();
  });
  document.getElementById("btn-reload-docx")?.addEventListener("click", () => {
    void reloadCurrentDocx();
  });
  document.getElementById("btn-generate-variants")?.addEventListener("click", () => {
    void generateVariants();
  });
  document.getElementById("btn-export-top")?.addEventListener("click", () => {
    void exportPackage();
  });
  document.getElementById("btn-export-sidebar")?.addEventListener("click", () => {
    void exportPackage();
  });

  attachDropzoneEvents(document.getElementById("welcome-dropzone"));
  attachDropzoneEvents(document.getElementById("workspace-dropzone"));

  root.querySelectorAll<HTMLInputElement>("[data-meta]").forEach((input) => {
    input.addEventListener("input", () => {
      const key = input.dataset.meta as keyof Pick<
        AppState,
        | "examTitle"
        | "schoolName"
        | "groupName"
        | "subjectName"
        | "gradeName"
        | "academicYear"
        | "durationText"
      >;
      state[key] = input.value;
    });
  });

  const startInput = document.getElementById("input-code-start") as HTMLInputElement | null;
  startInput?.addEventListener("change", () => {
    state.codeStart = Math.max(1, Math.min(9999, parseInt(startInput.value, 10) || 1201));
  });

  const countInput = document.getElementById("input-code-count") as HTMLInputElement | null;
  countInput?.addEventListener("change", () => {
    state.codeCount = Math.max(1, Math.min(99, parseInt(countInput.value, 10) || 4));
  });

  const keepPartChk = document.getElementById("chk-keep-part-order") as HTMLInputElement | null;
  keepPartChk?.addEventListener("change", () => {
    state.keepPartOrder = keepPartChk.checked;
  });

  const fitA4Chk = document.getElementById("chk-fit-a4") as HTMLInputElement | null;
  fitA4Chk?.addEventListener("change", () => {
    state.fitFourA4Pages = fitA4Chk.checked;
  });

  root.querySelectorAll<HTMLSelectElement>("[data-rule-part]").forEach((sel) => {
    sel.addEventListener("change", () => {
      const part = sel.dataset.rulePart;
      if (part) {
        state.rules[part] = parseInt(sel.value, 10) || 0;
      }
    });
  });

  root.querySelectorAll<HTMLElement>("[data-filter-part]").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.filterPart = btn.dataset.filterPart || "ALL";
      render();
    });
  });

  document.getElementById("btn-toggle-warnings")?.addEventListener("click", () => {
    state.showWarningsOnly = !state.showWarningsOnly;
    render();
  });

  root.querySelectorAll<HTMLElement>("[data-mc-pick]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const id = btn.dataset.mcPick;
      const letter = btn.dataset.letter || "";
      const draft = state.drafts.find((d) => d.id === id);
      if (!draft) return;
      draft.answerText = letter;
      draft.hasContentEdits = true;
      syncDraftIntoVariantsInPlace(draft);
      render();
    });
  });

  root.querySelectorAll<HTMLElement>("[data-tf-set]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const id = btn.dataset.tfSet;
      const idx = parseInt(btn.dataset.idx || "0", 10);
      const val = btn.dataset.val === "Đ" ? "Đ" : "S";
      const draft = state.drafts.find((d) => d.id === id);
      if (!draft) return;
      const chars = getTrueFalseChars(draft);
      while (chars.length <= idx) chars.push("S");
      chars[idx] = val;
      draft.answerText = buildTrueFalseAnswerText(chars);
      draft.hasContentEdits = true;
      syncDraftIntoVariantsInPlace(draft);
      render();
    });
  });

  root.querySelectorAll<HTMLInputElement>("[data-sa-input]").forEach((input) => {
    input.addEventListener("input", () => {
      const draft = state.drafts.find((d) => d.id === input.dataset.saInput);
      if (!draft) return;
      draft.answerText = input.value;
      draft.hasContentEdits = true;
      syncDraftIntoVariantsInPlace(draft);
    });
  });

  root.querySelectorAll<HTMLElement>("[data-split-id]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const id = btn.dataset.splitId;
      if (id) void splitDraft(id);
    });
  });

  root.querySelectorAll<HTMLElement>("[data-edit-id]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const id = btn.dataset.editId;
      if (id) openDraftEditor(id);
    });
  });

  root.querySelectorAll<HTMLElement>("[data-open-path]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const target = btn.dataset.openPath;
      if (target) void window.dtmix.openPath(target);
    });
  });

  root.querySelectorAll<HTMLElement>("[data-show-folder]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const target = btn.dataset.showFolder;
      if (target) void window.dtmix.showItemInFolder(target);
    });
  });

  // Editor modal events
  const ed = state.editingDraft;
  if (ed) {
    const closeEd = () => {
      state.editingDraft = null;
      render();
    };
    document.getElementById("btn-ed-close")?.addEventListener("click", closeEd);
    document.getElementById("btn-ed-cancel")?.addEventListener("click", closeEd);
    document.getElementById("btn-ed-save")?.addEventListener("click", saveDraftEditor);

    const numEl = document.getElementById("ed-number") as HTMLInputElement | null;
    numEl?.addEventListener("change", () => {
      ed.number = Math.max(1, parseInt(numEl.value, 10) || 1);
    });

    const typeEl = document.getElementById("ed-type") as HTMLSelectElement | null;
    typeEl?.addEventListener("change", () => {
      ed.type = typeEl.value as QuestionType;
      render();
    });

    const stemEl = document.getElementById("ed-stem") as HTMLTextAreaElement | null;
    stemEl?.addEventListener("input", () => {
      ed.stem = stemEl.value;
    });

    const saEl = document.getElementById("ed-sa-answer") as HTMLInputElement | null;
    saEl?.addEventListener("input", () => {
      ed.answerText = saEl.value;
    });

    document.getElementById("btn-ed-split-stuck")?.addEventListener("click", () => {
      const targetId = ed.id;
      const idx = state.drafts.findIndex((d) => d.id === targetId);
      if (idx >= 0) {
        state.drafts[idx] = ed;
      }
      state.editingDraft = null;
      void splitDraft(targetId);
    });

    document.getElementById("btn-ed-auto-split-mc")?.addEventListener("click", () => {
      void window.dtmix
        .extractMultipleChoiceOptions(`${ed.stem}\n${ed.options.join("\n")}`)
        .then((opts) => {
          if (opts.length >= 2) {
            ed.options = opts;
            const firstOptMatch = ed.stem.match(/(?:^|\n|\s{2,})A\s*[.:]/);
            if (firstOptMatch && firstOptMatch.index !== undefined) {
              ed.stem = ed.stem.slice(0, firstOptMatch.index).trim();
            }
            render();
          }
        });
    });

    document.getElementById("btn-ed-add-opt")?.addEventListener("click", () => {
      const nextLetter = optionLetterAt(ed.options.length);
      ed.options.push(`${nextLetter}. `);
      render();
    });

    root.querySelectorAll<HTMLElement>("[data-ed-mc-ans]").forEach((btn) => {
      btn.addEventListener("click", () => {
        ed.answerText = btn.dataset.edMcAns || "A";
        render();
      });
    });

    root.querySelectorAll<HTMLInputElement>("[data-ed-opt]").forEach((input) => {
      input.addEventListener("input", () => {
        const i = parseInt(input.dataset.edOpt || "0", 10);
        ed.options[i] = input.value;
      });
    });

    root.querySelectorAll<HTMLElement>("[data-ed-del-opt]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const i = parseInt(btn.dataset.edDelOpt || "0", 10);
        ed.options.splice(i, 1);
        render();
      });
    });

    document.getElementById("btn-ed-add-assert")?.addEventListener("click", () => {
      const nextLetter = assertionLetterAt(ed.assertions.length);
      ed.assertions.push(`${nextLetter}) `);
      const chars = getTrueFalseChars(ed);
      chars.push("S");
      ed.answerText = buildTrueFalseAnswerText(chars);
      render();
    });

    root.querySelectorAll<HTMLInputElement>("[data-ed-assert]").forEach((input) => {
      input.addEventListener("input", () => {
        const i = parseInt(input.dataset.edAssert || "0", 10);
        ed.assertions[i] = input.value;
      });
    });

    root.querySelectorAll<HTMLElement>("[data-ed-tf-ans]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const i = parseInt(btn.dataset.edTfAns || "0", 10);
        const val = btn.dataset.val === "Đ" ? "Đ" : "S";
        const chars = getTrueFalseChars(ed);
        while (chars.length <= i) chars.push("S");
        chars[i] = val;
        ed.answerText = buildTrueFalseAnswerText(chars);
        render();
      });
    });

    root.querySelectorAll<HTMLElement>("[data-ed-del-assert]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const i = parseInt(btn.dataset.edDelAssert || "0", 10);
        ed.assertions.splice(i, 1);
        const chars = getTrueFalseChars(ed);
        chars.splice(i, 1);
        ed.answerText = buildTrueFalseAnswerText(chars);
        render();
      });
    });
  }

  // Export modal close
  const closeExportModal = () => {
    state.exportModal = null;
    render();
  };
  document.getElementById("btn-export-modal-close")?.addEventListener("click", closeExportModal);
  document.getElementById("btn-export-modal-done")?.addEventListener("click", closeExportModal);

  // Update modal actions
  const closeUpdateModal = () => {
    if (state.updateProgress) return;
    state.updateModalOpen = false;
    render();
  };
  document.getElementById("btn-update-modal-close")?.addEventListener("click", closeUpdateModal);
  document.getElementById("btn-update-modal-done")?.addEventListener("click", closeUpdateModal);
  document.getElementById("btn-update-recheck")?.addEventListener("click", () => {
    void runCheckForUpdates(false);
  });
  document.getElementById("btn-update-install-now")?.addEventListener("click", () => {
    const asset = state.updateResult?.recommendedAsset;
    if (asset) void runInstallUpdate(asset, false);
  });
  document.getElementById("btn-update-save-only")?.addEventListener("click", () => {
    const asset = state.updateResult?.recommendedAsset;
    if (asset) void runInstallUpdate(asset, true);
  });
  root.querySelectorAll<HTMLElement>("[data-open-url]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const url = btn.dataset.openUrl;
      if (url) void window.dtmix.openExternalUrl(url);
    });
  });
}

function renderUpdateModal(): string {
  if (!state.updateModalOpen) return "";

  const res = state.updateResult;
  const asset = res?.recommendedAsset ?? null;
  const isBusy = Boolean(state.updateChecking || state.updateProgress);

  let bodyHtml = "";
  if (state.updateChecking) {
    bodyHtml = `
      <div style="display:flex; align-items:center; gap:10px; padding:12px 0;">
        <div class="spinner"></div>
        <span>Đang kiểm tra phiên bản mới từ GitHub...</span>
      </div>
    `;
  } else if (state.updateError) {
    bodyHtml = `
      <div class="error-banner" style="max-width:none;">${escapeHtml(state.updateError)}</div>
      <div style="color:var(--ink-muted); font-size:12px;">
        Phiên bản hiện tại: <strong>v${escapeHtml(state.appVersion)}</strong>
      </div>
    `;
  } else if (res && res.hasUpdate) {
    const sizeText = asset && asset.size > 0 ? ` (${formatBytesMB(asset.size)})` : "";
    const progressHtml = state.updateProgress
      ? `
        <div class="field-group">
          <div style="display:flex; justify-content:space-between; font-size:12px; font-weight:600;">
            <span>${escapeHtml(state.updateProgress.message)}</span>
            <span>${state.updateProgress.percent}%</span>
          </div>
          <div class="progress-track">
            <div class="progress-fill" style="width:${state.updateProgress.percent}%;"></div>
          </div>
        </div>
      `
      : "";

    const doneHtml = state.updateDoneMessage
      ? `<div class="variant-status">${escapeHtml(state.updateDoneMessage)}</div>`
      : "";

    bodyHtml = `
      <div class="detect-pill">Phát hiện phiên bản mới: v${escapeHtml(
        res.latestVersion
      )} (hiện tại: v${escapeHtml(res.currentVersion)})</div>
      ${
        res.releaseNotes
          ? `<div class="field-group">
              <label class="field-label">Ghi chú phát hành</label>
              <div class="release-notes-box">${escapeHtml(res.releaseNotes)}</div>
            </div>`
          : ""
      }
      ${
        asset
          ? `<div class="last-export-card">
              <div><strong>Tệp cập nhật phù hợp cho máy bạn:</strong></div>
              <div>📦 ${escapeHtml(asset.name)}${escapeHtml(sizeText)}</div>
            </div>`
          : `<div class="notice-box" style="margin-top:0;">Không tìm thấy tệp tự động cho hệ điều hành này. Vui lòng nhấn "Mở trang GitHub" để tải thủ công.</div>`
      }
      ${progressHtml}
      ${doneHtml}
    `;
  } else if (res) {
    bodyHtml = `
      <div class="variant-status">
        ✓ Bạn đang sử dụng phiên bản mới nhất: <strong>v${escapeHtml(res.currentVersion)}</strong> (GitHub: v${escapeHtml(res.latestVersion)}).
      </div>
      ${
        res.releaseNotes
          ? `<div class="field-group">
              <label class="field-label">Thông tin bản hiện tại (${escapeHtml(res.tagName)})</label>
              <div class="release-notes-box">${escapeHtml(res.releaseNotes)}</div>
            </div>`
          : ""
      }
    `;
  }

  const githubUrl = res?.releaseUrl || "https://github.com/dtoffice1921/DTMix/releases";

  return `
    <div class="modal-backdrop">
      <div class="modal">
        <div class="modal-header">
          <h3>Kiểm tra cập nhật DTMix</h3>
          <button class="btn btn-secondary btn-xs" id="btn-update-modal-close" ${isBusy ? "disabled" : ""}>✕</button>
        </div>
        <div class="modal-body">
          ${bodyHtml}
        </div>
        <div class="modal-footer">
          <button class="btn btn-secondary" data-open-url="${escapeHtml(githubUrl)}">Mở trang GitHub</button>
          ${
            !state.updateChecking && !state.updateProgress
              ? `<button class="btn btn-secondary" id="btn-update-recheck">Kiểm tra lại</button>`
              : ""
          }
          ${
            res?.hasUpdate && asset && !state.updateProgress
              ? `<button class="btn btn-soft" id="btn-update-save-only">Tải về Downloads</button>
                 <button class="btn btn-primary" id="btn-update-install-now">Tải & Cập nhật ngay</button>`
              : ""
          }
          <button class="btn btn-secondary" id="btn-update-modal-done" ${isBusy ? "disabled" : ""}>Đóng</button>
        </div>
      </div>
    </div>
  `;
}

function render(): void {
  const root = document.getElementById("app");
  if (!root) return;

  const mainHtml = state.drafts.length === 0 ? renderWelcome() : renderWorkspace();
  const busyHtml = state.busyMessage
    ? `<div class="busy-overlay"><div class="busy-card"><div class="spinner"></div><span>${escapeHtml(state.busyMessage)}</span></div></div>`
    : "";

  root.innerHTML = `${mainHtml}${renderEditorModal()}${renderExportModal()}${renderUpdateModal()}${busyHtml}`;
  bindEvents();
}

function bootstrap(): void {
  render();

  void window.dtmix.getAppVersion().then((ver) => {
    if (ver) {
      state.appVersion = ver;
      render();
    }
  });

  window.dtmix.onTriggerOpen(() => {
    void chooseAndLoadDocx();
  });

  window.dtmix.onTriggerCheckUpdate(() => {
    void runCheckForUpdates(false);
  });

  window.dtmix.onUpdateProgress((prog) => {
    state.updateProgress = prog;
    render();
  });

  window.dtmix.onOpenDocxPath((filePath) => {
    void loadDocxFromPath(filePath);
  });

  void window.dtmix.getInitialDocxPath().then((filePath) => {
    if (filePath) {
      void loadDocxFromPath(filePath);
    }
  });

  // Silent background check at startup; offline failures remain silent.
  setTimeout(() => {
    void runCheckForUpdates(true);
  }, 1500);
}

bootstrap();
