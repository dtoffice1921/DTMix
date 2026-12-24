import { posixBasename, posixNormalize, randomUUID } from "./platform";
import JSZip from "jszip";
import {
  A4_FOUR_PAGE_CANDIDATES,
  PRESERVE_TEMPLATE_PROFILE,
  adjustedSectionProperties,
  blankPageSection,
  defaultA4SectionXML,
  columnTextWidth,
  snugProfile,
  rightTextMargin,
  sectionBreak,
  sectionEndParagraph,
  stringAttribute,
} from "./layoutProfiles";
import { countExamPages, defaultTextSize } from "./pageCounter";
import { inlineWidth } from "./textMetrics";
import {
  DocxExportLayoutSummary,
  DocxLayoutProfile,
  ExamExportInfo,
  MixedQuestion,
  MixedVariant,
} from "./types";
import {
  extractMultipleChoiceOptions,
  extractTrueFalseAssertions,
  foldVietnamese,
  isClosingNote,
  isEndMarker,
  isEssayInstruction,
  isPrecededByDegreeOrUnit,
} from "./wordImportService";
import { exportAnswerXLSXBuffer, generateTNMakerQRCodes, labelAt } from "./xlsxQrExport";
import {
  KEEP_TAG_REGEX,
  PPR_BLOCK_REGEX,
  PPR_SELF_CLOSE_REGEX,
  RUN_BLOCK_REGEX,
  SAFE_P_OPEN_REGEX,
  SPACING_TAG_REGEX,
  TABS_BLOCK_REGEX,
  TAB_RUN_STRIP_REGEX,
  T_TAG_CAPTURE_REGEX,
  cleanExamFormatting,
  cleanOptionRuns,
  cleanStemParagraph,
  detectPart,
  detectedQuestionNumber,
  escapeXml,
  isOptionOrAssertionText,
  isPartInstruction,
  normalizeTypography,
  normalizedContent,
  replacingChoiceLabel,
  replacingQuestionNumber,
  samePart,
  sanitizeDocumentBody,
  splitStemIfContainsImage,
  stripAnswerFormatting,
  topLevelXMLBlocks,
  unescapeXml,
  uniquePreservingOrder,
  visibleText,
} from "./xmlUtils";

export interface TemplateQuestion {
  sourceNumber: number;
  blocks: string[];
}

export interface TemplatePart {
  name: string;
  leadingBlocks: string[];
  questions: TemplateQuestion[];
}

export interface TemplateBody {
  leadingBlocks: string[];
  parts: TemplatePart[];
  /** Notes to candidates that follow the end marker. */
  closingNotes: string[];
}

interface OptionSegment {
  label: string;
  pPr: string;
  runs: string;
}

const FIRST_TABLE_REGEX = /<w:tbl\b[\s\S]*?<\/w:tbl>/g;
const RUN_OPEN_REGEX = /<w:r(?:\s[^>]*)?>/g;
const DASH_TEXT_ONLY_REGEX = /<w:t(?:\s[^<>]*)?>[\s\-–—_]{3,}<\/w:t>/;
const T_TAG_ATTRS_CAPTURE_REGEX = /<w:t\b([^>]*)>([\s\S]*?)<\/w:t>/g;
const TRAILING_PAGE_BREAK_REGEX =
  /<w:p\b[^>]*>(?:(?!<\/w:p>).)*<w:br\b(?=[^>]*w:type="page")[^>]*\/>(?:(?!<\/w:p>).)*<\/w:p>\s*$/s;
const EXAM_CODE_REGEX = /Mã đề\s+\d+/g;
const SBD_REGEX = /Số\s*báo\s*danh/gi;
const DURATION_VALUE_REGEX = /(Thời\s*gian\s*(?:làm\s*bài)?\s*:\s*)\d+/i;
const FOOTER_REL_TAG_REGEX = /<Relationship\b(?=[^>]*Type="[^"]*\/footer")[^>]*\/>/gs;
const FOOTER_DEFAULT_REF_REGEX = /<w:footerReference\b[^>]*w:type="default"[^>]*r:id="([^"]+)"/;
const MAX_REL_ID_REGEX = /\bId="rId(\d+)"/g;
const FLD_SIMPLE_SECTION_REPLACE_REGEX =
  /(<w:fldSimple\b[^>]*w:instr="SECTIONPAGES"[^>]*>[\s\S]*?<w:t[^>]*>)([\s\S]*?)(<\/w:t>[\s\S]*?<\/w:fldSimple>)/g;
const RIGHT_TAB_REGEX = /<w:tab\b(?=[^>]*w:val="right")[^>]*\/>/g;
const TAB_POS_ATTR_REGEX = /w:pos="\d+"/;
const GRID_COL_REGEX = /<w:gridCol\b[^>]*\/>/g;
const TCW_TAG_REGEX = /<w:tcW\b[^>]*\/>/g;
const WIDTH_ATTR_REGEX = /w:w="(\d+)"/;
const TR_BLOCK_REGEX = /<w:tr\b[\s\S]*?<\/w:tr>/g;
const TC_BLOCK_REGEX = /<w:tc\b[\s\S]*?<\/w:tc>/g;
const T_TAG_FULL_REGEX = /<w:t\b[^>]*>[\s\S]*?<\/w:t>/g;
const DOTS_SHORT_REGEX = /\.{3,}/g;
/** Leaves a header or footer empty, and too low to push the text of the page aside. */
const EMPTY_LINE_XML = '<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/></w:pPr></w:p>';
/** Word processors differ by about this much in how tall they set the same page. */
const PAGE_HEADROOM = 0.03;
/** Stands in "(Đề thi có N trang)" until the exam is laid out and its pages are counted. */
const PENDING_PAGE_COUNT = 4;
const UPDATE_FIELDS_TAG_REGEX = /<w:updateFields\b[^>]*\/>/g;
const SPLIT_LABEL_MC_REGEX = /(?:^|[\s\t\n]+|(?<=[;)\],])|(?<=\p{Ll}\.))([B-D]\s*[:.])/gu;
const SPLIT_LABEL_TF_REGEX = /(?:^|[\s\t\n]+|(?<=[;)\],])|(?<=\p{Ll}\.))([b-d]\s*[:\)\.])/gu;
const OPT_START_MC_REGEX = /^\s*([A-D])\s*[:.]/;
const OPT_START_TF_REGEX = /^\s*([a-d])\s*[:\)\.]/;
const OPT_SINGLE_MC_REGEX = /^\s*([A-D])\s*$/;
const OPT_SINGLE_TF_REGEX = /^\s*([a-d])\s*$/;
const CHOICE_TEXT_MC_REGEX = /^([A-D])\.\s*([\s\S]*)$/i;
const CHOICE_TEXT_TF_REGEX = /^([a-d])[\)\.]\s*([\s\S]*)$/i;
const SPLIT_CHOICE_MC_REGEX = /^\s*([A-D])[.:]/i;
const SPLIT_CHOICE_TF_REGEX = /^\s*([a-d])[\).]/i;
const ANSWER_KEY_PREFIX_REGEX =
  /^(?:[A-D]\s*[:.]|(?:Đáp\s*án(?:\s*đúng)?|ĐÁP\s*ÁN(?:\s*ĐÚNG)?|DAP\s*AN(?:\s*DUNG)?|Đ\/?A|DA|Key|KEY|KQ|Kết\s*quả|KẾT\s*QUẢ|Trả\s*lời|TRẢ\s*LỜI)\s*[:：.-]?)/i;
const ANSWER_KEY_NUMBER_REGEX = /^-?\d+(?:[,.]\d+)?(?:\s*[a-zA-Z%°/]+)?$/;

function isPureBlankParagraph(block: string): boolean {
  if (!block.startsWith("<w:p") || block.startsWith("<w:pPr")) return false;
  const hasVisible = visibleText(block).trim() !== "";
  const hasVisual =
    block.includes("<w:drawing") ||
    block.includes("<m:oMath") ||
    block.includes("<w:pict") ||
    block.includes("<w:object");
  return !hasVisible && !hasVisual;
}

function cleanPartHeaderParagraph(
  xml: string,
  beforeTwips: number,
  afterTwips: number,
  lineSpacing240: number
): string {
  let result = xml;
  result = result.replace(SPACING_TAG_REGEX, "");
  result = result.replace(TABS_BLOCK_REGEX, "");
  result = result.replace(KEEP_TAG_REGEX, "");
  const spacingAndKeep = `<w:keepNext/><w:spacing w:before="${beforeTwips}" w:after="${afterTwips}" w:line="${lineSpacing240}" w:lineRule="auto"/>`;

  const pPrM = result.match(PPR_BLOCK_REGEX);
  if (pPrM && pPrM.index !== undefined) {
    const closeIdx = result.indexOf("</w:pPr>", pPrM.index);
    if (closeIdx !== -1) {
      return result.slice(0, closeIdx) + spacingAndKeep + result.slice(closeIdx);
    }
  }
  const selfCloseM = result.match(/<w:pPr\b[^>]*\/>/);
  if (selfCloseM && selfCloseM.index !== undefined) {
    return (
      result.slice(0, selfCloseM.index) +
      `<w:pPr>${spacingAndKeep}</w:pPr>` +
      result.slice(selfCloseM.index + selfCloseM[0].length)
    );
  }
  const pOpenM = result.match(SAFE_P_OPEN_REGEX);
  if (pOpenM && pOpenM.index !== undefined) {
    const ins = pOpenM.index + pOpenM[0].length;
    return result.slice(0, ins) + `<w:pPr>${spacingAndKeep}</w:pPr>` + result.slice(ins);
  }
  return result;
}

function cleanPartLeadingBlocks(
  blocks: string[],
  isFirstPart: boolean,
  profile: DocxLayoutProfile
): string[] {
  const filtered = blocks.filter((b) => !isPureBlankParagraph(b));
  return filtered.map((blk, idx) => {
    if (!blk.startsWith("<w:p") || blk.startsWith("<w:pPr")) return blk;
    return cleanPartHeaderParagraph(
      blk,
      idx === 0 && !isFirstPart
        ? profile.partHeaderBeforeTwips
        : Math.max(20, Math.floor(profile.partHeaderBeforeTwips / 2)),
      idx === filtered.length - 1 ? profile.partHeaderAfterTwips : 20,
      Math.max(240, profile.lineSpacing240)
    );
  });
}

export function parseTemplateBody(body: string): TemplateBody {
  const result: TemplateBody = { leadingBlocks: [], parts: [], closingNotes: [] };
  let currentPart: TemplatePart | null = null;
  let currentQuestion: TemplateQuestion | null = null;
  let currentQuestionHasOptions = false;
  let isPastEnd = false;

  const isBlankSpacer = (blk: string) => isPureBlankParagraph(blk);

  const finishQuestion = () => {
    if (!currentQuestion) return;
    const isEssayPart =
      (currentPart && foldVietnamese(currentPart.name).includes("tu luan")) ||
      currentPart?.name === "Phần IV" ||
      currentPart?.leadingBlocks.some((b) => isEssayInstruction(visibleText(b)));
    if (!isEssayPart) {
      while (
        currentQuestion.blocks.length > 0 &&
        isBlankSpacer(currentQuestion.blocks[currentQuestion.blocks.length - 1])
      ) {
        currentQuestion.blocks.pop();
      }
    }
    currentPart?.questions.push(currentQuestion);
    currentQuestion = null;
    currentQuestionHasOptions = false;
  };

  const finishPart = () => {
    finishQuestion();
    if (currentPart) {
      while (
        currentPart.leadingBlocks.length > 0 &&
        isBlankSpacer(currentPart.leadingBlocks[currentPart.leadingBlocks.length - 1])
      ) {
        currentPart.leadingBlocks.pop();
      }
      result.parts.push(currentPart);
    }
    currentPart = null;
  };

  for (const block of topLevelXMLBlocks(body)) {
    const text = visibleText(block).trim();
    if (text === "") {
      if (isPastEnd) continue;
      if (currentQuestion) currentQuestion.blocks.push(block);
      else if (currentPart) currentPart.leadingBlocks.push(block);
      else result.leadingBlocks.push(block);
      continue;
    }

    const hasNumPr = block.includes("<w:numPr>") || block.includes("<w:numPr ");
    const explicitNumber = detectedQuestionNumber(text);
    if (explicitNumber !== null) {
      isPastEnd = false;
      if (!currentPart) currentPart = { name: "Phần I", leadingBlocks: [], questions: [] };
      finishQuestion();
      currentQuestion = { sourceNumber: explicitNumber, blocks: [block] };
      currentQuestionHasOptions = false;
      continue;
    }

    const partName = detectPart(text)?.name ?? null;
    if (partName) {
      isPastEnd = false;
      finishPart();
      currentPart = { name: partName, leadingBlocks: [block], questions: [] };
      continue;
    }

    // Kept apart from the last question, which is shuffled; each code gets its
    // own end marker. An answer key below the marker is not printed.
    if (isEndMarker(text)) {
      isPastEnd = true;
      finishQuestion();
      continue;
    }
    if (isPastEnd) {
      if (isClosingNote(text) && !block.startsWith("<w:tbl")) result.closingNotes.push(block);
      continue;
    }

    if (isPartInstruction(text, currentQuestion !== null)) {
      if (currentPart) currentPart.leadingBlocks.push(block);
      else result.leadingBlocks.push(block);
      continue;
    }

    if (hasNumPr) {
      if (!currentPart) currentPart = { name: "Phần I", leadingBlocks: [], questions: [] };
      finishQuestion();
      const nextNum = currentPart.questions.length + 1;
      currentQuestion = { sourceNumber: nextNum, blocks: [block] };
      currentQuestionHasOptions = false;
      continue;
    }

    const isEssayPart =
      (currentPart && foldVietnamese(currentPart.name).includes("tu luan")) ||
      currentPart?.name === "Phần IV" ||
      currentPart?.leadingBlocks.some((b) => isEssayInstruction(visibleText(b))) === true;
    const isTrueFalsePart = samePart(currentPart?.name ?? "", "Phần II");
    const isOpt = isOptionOrAssertionText(text, isTrueFalsePart) && !isEssayPart;
    if (isOpt) {
      currentQuestionHasOptions = true;
      if (currentQuestion) {
        currentQuestion.blocks.push(block);
      } else {
        if (!currentPart) currentPart = { name: "Phần I", leadingBlocks: [], questions: [] };
        currentQuestion = { sourceNumber: currentPart.questions.length + 1, blocks: [block] };
      }
      continue;
    }

    if (currentQuestion && currentQuestionHasOptions && !isEssayPart) {
      if (!currentPart) currentPart = { name: "Phần I", leadingBlocks: [], questions: [] };
      finishQuestion();
      currentQuestion = { sourceNumber: currentPart.questions.length + 1, blocks: [block] };
      currentQuestionHasOptions = false;
      continue;
    }

    if (currentQuestion) currentQuestion.blocks.push(block);
    else if (currentPart) currentPart.leadingBlocks.push(block);
    else result.leadingBlocks.push(block);
  }

  finishPart();
  return result;
}

function replaceExamCode(text: string, code: number): string {
  return text.replace(EXAM_CODE_REGEX, () => `Mã đề ${code}`);
}

function replacingDuration(text: string, minutes: string): string {
  return text.replace(DURATION_VALUE_REGEX, (_m, prefix) => `${prefix}${minutes}`);
}

function lengtheningStudentNumberDots(row: string): string {
  const cells = Array.from(row.matchAll(TC_BLOCK_REGEX)).reverse();
  let result = row;
  for (const cm of cells) {
    if (cm.index === undefined) continue;
    let cell = cm[0];
    if (!foldVietnamese(visibleText(cell)).includes("sbd")) continue;
    const textNodes = Array.from(cell.matchAll(T_TAG_FULL_REGEX)).reverse();
    for (const tm of textNodes) {
      if (tm.index === undefined) continue;
      let node = tm[0];
      const dots = Array.from(node.matchAll(DOTS_SHORT_REGEX)).reverse();
      for (const dm of dots) {
        if (dm.index !== undefined && dm[0].length < 16) {
          node = node.slice(0, dm.index) + ".".repeat(16) + node.slice(dm.index + dm[0].length);
        }
      }
      cell = cell.slice(0, tm.index) + node + cell.slice(tm.index + tm[0].length);
    }
    result = result.slice(0, cm.index) + cell + result.slice(cm.index + cm[0].length);
  }
  return result;
}

function resizeStudentInfoTable(xml: string): string {
  const scanLimit = Math.min(24000, xml.length);
  const scanSlice = xml.slice(0, scanLimit);
  const tables = Array.from(scanSlice.matchAll(FIRST_TABLE_REGEX)).reverse();
  let result = xml;

  const updatingTags = (source: string, tagRegex: RegExp, widths: number[]): string => {
    let output = source;
    const matches = Array.from(source.matchAll(tagRegex)).slice(0, widths.length).reverse();
    for (let revIdx = 0; revIdx < matches.length; revIdx++) {
      const m = matches[revIdx];
      const origIdx = matches.length - 1 - revIdx;
      if (m.index === undefined) continue;
      const updatedTag = m[0].replace(WIDTH_ATTR_REGEX, () => `w:w="${widths[origIdx]}"`);
      output = output.slice(0, m.index) + updatedTag + output.slice(m.index + m[0].length);
    }
    return output;
  };

  for (const tm of tables) {
    if (tm.index === undefined) continue;
    let table = tm[0];
    const tableText = foldVietnamese(visibleText(table));
    if (!tableText.includes("so bao danh") && !tableText.includes("sbd")) continue;
    const gridStart = table.indexOf("<w:tblGrid>");
    const gridEnd = table.indexOf("</w:tblGrid>", gridStart);
    if (gridStart === -1 || gridEnd === -1) continue;

    const contentsStart = gridStart + "<w:tblGrid>".length;
    const gridContents = table.slice(contentsStart, gridEnd);
    const gridMatches = Array.from(gridContents.matchAll(GRID_COL_REGEX));
    if (gridMatches.length < 3) continue;

    const oldWidths: number[] = [];
    for (const gm of gridMatches.slice(0, 3)) {
      const wm = gm[0].match(WIDTH_ATTR_REGEX);
      if (!wm) break;
      oldWidths.push(parseInt(wm[1], 10));
    }
    if (oldWidths.length !== 3) continue;

    const total = oldWidths.reduce((a, b) => a + b, 0);
    const firstWidth = Math.round(total * 0.42);
    const secondWidth = Math.round(total * 0.33);
    const newWidths = [firstWidth, secondWidth, total - firstWidth - secondWidth];

    const updatedGrid = updatingTags(gridContents, GRID_COL_REGEX, newWidths);
    table = table.slice(0, contentsStart) + updatedGrid + table.slice(gridEnd);

    const rowMatches = Array.from(table.matchAll(TR_BLOCK_REGEX));
    const studentRowMatch = rowMatches.find((rm) =>
      foldVietnamese(visibleText(rm[0])).includes("so bao danh")
    );
    if (!studentRowMatch || studentRowMatch.index === undefined) continue;
    const adjustedRow = lengtheningStudentNumberDots(
      updatingTags(studentRowMatch[0], TCW_TAG_REGEX, newWidths)
    );
    table =
      table.slice(0, studentRowMatch.index) +
      adjustedRow +
      table.slice(studentRowMatch.index + studentRowMatch[0].length);

    result = result.slice(0, tm.index) + table + result.slice(tm.index + tm[0].length);
  }
  return result;
}

/** The subject as printed on exams, in capitals: "Vật lí" becomes "VẬT LÝ". */
function printedSubject(subject: string): string {
  return subject.normalize("NFC").trim().toLocaleUpperCase("vi").replace(/VẬT\s+LÍ/g, "VẬT LÝ");
}

function printedSubjectWithGrade(info: ExamExportInfo): string {
  const subject = printedSubject(info.subject || "Vật lí");
  const escapedGrade = info.grade.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const hasGrade = info.grade === "" || new RegExp(`\\b${escapedGrade}\\s*$`, "i").test(subject);
  return hasGrade ? subject : `${subject} ${info.grade}`;
}

/**
 * Rewrites the "Môn: ..." lines of the header. Word often splits such a line
 * into several runs, so it is matched as a whole: the first run takes the new
 * text, and the others keep only what comes after the subject (the duration).
 */
function replacingSubject(header: string, info: ExamExportInfo): string {
  if (!info.subject) return header;
  type TextRun = { start: number; end: number; text: string };
  const lines: TextRun[][] = [];
  let previousEnd = 0;
  for (const m of header.matchAll(T_TAG_ATTRS_CAPTURE_REGEX)) {
    const start = (m.index ?? 0) + `<w:t${m[1]}>`.length;
    const between = header.slice(previousEnd, start);
    if (lines.length === 0 || /<w:(?:br|tab)\b|<\/w:p>/.test(between)) lines.push([]);
    lines[lines.length - 1].push({ start, end: start + m[2].length, text: unescapeXml(m[2]) });
    previousEnd = start + m[2].length;
  }

  const subject = foldVietnamese(info.subject).trim().replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const label = new RegExp(`^mon(?:\\s*(?:hoc|thi))?(?:\\s*:|\\s+${subject}(?![a-z]))`);
  let result = header;
  for (const line of lines.reverse()) {
    const text = line.map((run) => run.text).join("");
    if (!label.test(foldVietnamese(text).trim())) continue;
    const durationAt = text.search(/[\s\-–—,;]*Thời\s*gian/i);
    const subjectEnd = durationAt === -1 ? text.length : durationAt;
    let runEnd = text.length;
    for (let i = line.length - 1; i >= 0; i--) {
      const run = line[i];
      const runStart = runEnd - run.text.length;
      let kept = text.slice(Math.max(runStart, subjectEnd), runEnd);
      if (info.durationMinutes) {
        kept = replacingDuration(kept, info.durationMinutes).replace(/PHÚT|Phút/g, "phút");
      }
      if (i === 0) kept = `MÔN: ${printedSubjectWithGrade(info)}${kept}`;
      result = result.slice(0, run.start) + escapeXml(kept) + result.slice(run.end);
      runEnd = runStart;
    }
  }
  return result;
}

function replacingHeaderFields(xml: string, info: ExamExportInfo, code: number): string {
  const phan1Idx = xml.search(/PHẦN I/i);
  const cutoff = phan1Idx !== -1 ? phan1Idx : Math.min(16000, xml.length);
  const headerSlice = replacingSubject(xml.slice(0, cutoff), info);
  const tailSlice = xml.slice(cutoff);

  const matches = Array.from(headerSlice.matchAll(T_TAG_ATTRS_CAPTURE_REGEX)).reverse();
  let result = headerSlice;
  for (const m of matches) {
    if (m.index === undefined) continue;
    const whole = m[0];
    const attrs = m[1];
    const raw = m[2];
    const valueStart = m.index + `<w:t${attrs}>`.length;
    const valueEnd = valueStart + raw.length;
    const decoded = unescapeXml(raw).trim();
    const normalized = foldVietnamese(decoded);

    let replacement: string | null = null;
    if (normalized.startsWith("truong") && info.school) {
      replacement = info.school;
    } else if (normalized.startsWith("to ") && info.group) {
      replacement = info.group;
    } else if (normalized.startsWith("nam hoc") && info.academicYear) {
      replacement = `NĂM HỌC ${info.academicYear}`;
    } else if (/^thoi gian(?:\s+lam bai)?\s*:/.test(normalized) && info.durationMinutes) {
      replacement = replacingDuration(decoded, info.durationMinutes)
        .replace(/PHÚT/g, "phút")
        .replace(/Phút/g, "phút");
    } else if (normalized.startsWith("de kiem tra") && info.title) {
      replacement = info.title;
    } else if (normalized.startsWith("so bao danh")) {
      replacement = decoded.replace(SBD_REGEX, "SBD");
    } else if (/^ma de\b.*\d/.test(normalized)) {
      replacement = `Mã đề ${code}`;
    }

    if (replacement !== null) {
      result = result.slice(0, valueStart) + escapeXml(replacement) + result.slice(valueEnd);
    }
  }
  const updatedHeader = replaceExamCode(result, code);
  return resizeStudentInfoTable(updatedHeader + tailSlice);
}

function examHeaderXML(
  info: ExamExportInfo,
  code: number,
  pageCount = 4,
  fontHalfPoints = 24
): string {
  const halfPts = Math.max(24, fontHalfPoints);
  const school = info.school || "TRƯỜNG THCS VÀ THPT PHÚ TÂN";
  const group = info.group || "TỔ LÝ - TIN";
  const title = info.title || "ĐỀ KIỂM TRA THƯỜNG XUYÊN LẦN 1";
  const academicYear = info.academicYear || "2026 - 2027";
  const duration = info.durationMinutes || "45";
  const borders =
    '<w:top w:val="nil"/><w:left w:val="nil"/><w:bottom w:val="nil"/><w:right w:val="nil"/><w:insideH w:val="nil"/><w:insideV w:val="nil"/>';
  const pageCountRun = `<w:r><w:rPr><w:i/><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>(Đề thi có ${pageCount} trang)</w:t></w:r>`;
  const headerCellLeft = `<w:tc><w:tcPr><w:tcW w:w="4933" w:type="dxa"/></w:tcPr><w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>${escapeXml(school)}</w:t><w:br/></w:r><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:b/><w:sz w:val="${halfPts}"/></w:rPr><w:t>${escapeXml(group)}</w:t><w:br/><w:br/></w:r><w:r><w:t>--------------------</w:t><w:br/></w:r>${pageCountRun}</w:p></w:tc>`;
  const headerCellRight = `<w:tc><w:tcPr><w:tcW w:w="4933" w:type="dxa"/></w:tcPr><w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:b/><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>${escapeXml(title)}</w:t><w:br/></w:r><w:r><w:rPr><w:b/><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>NĂM HỌC ${escapeXml(academicYear)}</w:t><w:br/></w:r><w:r><w:rPr><w:b/><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>MÔN: ${escapeXml(printedSubjectWithGrade(info))}</w:t><w:br/></w:r><w:r><w:rPr><w:i/><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>Thời gian làm bài: ${escapeXml(duration)} phút</w:t></w:r></w:p></w:tc>`;
  const headerTable = `<w:tbl><w:tblPr><w:tblStyle w:val="TDTN_Table"/><w:tblW w:type="auto" w:w="0"/><w:tblBorders>${borders}</w:tblBorders></w:tblPr><w:tblGrid><w:gridCol w:w="4933"/><w:gridCol w:w="4933"/></w:tblGrid><w:tr>${headerCellLeft}${headerCellRight}</w:tr></w:tbl><w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/></w:pPr></w:p>`;
  const studentTable = `<w:tbl><w:tblPr><w:tblStyle w:val="TDTN_Table"/><w:tblW w:type="auto" w:w="0"/><w:tblBorders>${borders}</w:tblBorders></w:tblPr><w:tblGrid><w:gridCol w:w="5920"/><w:gridCol w:w="1973"/><w:gridCol w:w="1973"/></w:tblGrid><w:tr><w:tc><w:tcPr><w:tcW w:w="5920" w:type="dxa"/><w:tcBorders><w:bottom w:sz="8" w:val="single" w:color="000000"/></w:tcBorders></w:tcPr><w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>Họ và tên: ..............................................................</w:t></w:r></w:p></w:tc><w:tc><w:tcPr><w:tcW w:w="1973" w:type="dxa"/><w:tcBorders><w:bottom w:sz="8" w:val="single" w:color="000000"/></w:tcBorders></w:tcPr><w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>SBD: ................</w:t></w:r></w:p></w:tc><w:tc><w:tcPr><w:tcW w:w="1973" w:type="dxa"/><w:tcBorders><w:bottom w:sz="8" w:val="single" w:color="000000"/></w:tcBorders></w:tcPr><w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:b/><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>Mã đề ${code}</w:t></w:r></w:p></w:tc></w:tr></w:tbl><w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/></w:pPr></w:p>`;
  return headerTable + studentTable;
}

function ensureExamHeader(
  xml: string,
  info: ExamExportInfo,
  code: number,
  pageCount = 4,
  fontHalfPoints = 24
): string {
  const folded = foldVietnamese(xml.slice(0, 12000));
  if (folded.includes("ho va ten") && folded.includes("ma de") && folded.includes("nam hoc")) {
    return xml;
  }
  return examHeaderXML(info, code, pageCount, fontHalfPoints) + xml;
}

function removingTrailingPageBreakParagraphs(xml: string): string {
  let result = xml;
  while (true) {
    const tailStart = Math.max(0, result.length - 8000);
    const tail = result.slice(tailStart);
    const m = tail.match(TRAILING_PAGE_BREAK_REGEX);
    if (!m || m.index === undefined) break;
    if (visibleText(m[0]).trim() !== "") break;
    result = result.slice(0, tailStart + m.index) + result.slice(tailStart + m.index + m[0].length);
  }
  return result;
}

function appendingEndMarker(xml: string, fontHalfPoints = 24): string {
  const halfPts = Math.max(24, fontHalfPoints);
  const tail = xml.slice(-2500);
  const normalized = foldVietnamese(visibleText(tail)).trim();
  if (normalized.endsWith("- het -")) return xml;
  const marker = `<w:p><w:pPr><w:spacing w:before="40" w:after="0" w:line="240" w:lineRule="auto"/><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/><w:b/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr><w:t xml:space="preserve">- HẾT -</w:t></w:r></w:p>`;
  return xml + marker;
}

/** The room answer options have, and the size of the text that does not set its own. */
interface OptionArea {
  widthTwips: number;
  textSizePt: number;
}

const OPTION_INDENT_TWIPS = 360;
/** Least room between an option and the next one on its line, in points. */
const OPTION_GAP_PT = 8;

/**
 * Sets the options on one, two or four lines, whichever is the fewest their
 * widths allow, aligned with tab stops.
 */
function layoutOptionRunsIntoRows(
  optionRuns: string[],
  profile: DocxLayoutProfile,
  area: OptionArea
): string[] {
  const halfPts = Math.max(24, profile.fontSizePt * 2);
  const lineSpacing = Math.max(240, profile.lineSpacing240);
  const font =
    '<w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/>';
  const rPrDefault = `<w:rPr>${font}<w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr>`;
  const tabRun = `<w:r>${rPrDefault}<w:tab/></w:r>`;

  const uniformSize = profile.forceUniformFontSize ? halfPts / 2 : undefined;
  const widths = optionRuns.map((runs) => inlineWidth(runs, area.textSizePt, uniformSize));
  const stopsFor = (perRow: number): number[] => {
    const step = Math.floor((area.widthTwips - OPTION_INDENT_TWIPS) / perRow);
    return Array.from({ length: perRow }, (_, column) => OPTION_INDENT_TWIPS + column * step);
  };
  const fits = (perRow: number): boolean => {
    const stops = stopsFor(perRow);
    return widths.every((width, index) => {
      const column = index % perRow;
      const isLast = column === perRow - 1;
      const room = ((isLast ? area.widthTwips : stops[column + 1]) - stops[column]) / 20;
      return width + (isLast ? 0 : OPTION_GAP_PT) <= room;
    });
  };
  const perRow = optionRuns.length > 2 && fits(4) ? 4 : fits(2) ? 2 : 1;

  const tabs = stopsFor(perRow)
    .map((position) => `<w:tab w:val="left" w:pos="${position}"/>`)
    .join("");
  const pPr = `<w:pPr><w:tabs>${tabs}</w:tabs><w:spacing w:before="${profile.optionBeforeTwips}" w:after="${profile.optionAfterTwips}" w:line="${lineSpacing}" w:lineRule="auto"/><w:ind w:left="0" w:right="0" w:firstLine="0"/><w:jc w:val="left"/>${rPrDefault}</w:pPr>`;
  const rows: string[] = [];
  for (let start = 0; start < optionRuns.length; start += perRow) {
    const row = optionRuns.slice(start, start + perRow).map((runs) => tabRun + runs);
    rows.push(`<w:p>${pPr}${row.join("")}</w:p>`);
  }
  return rows;
}

function renderPlainOptionsBlocks(
  mixed: MixedQuestion,
  profile: DocxLayoutProfile,
  area: OptionArea
): string[] {
  if (mixed.type !== "multipleChoice" && mixed.type !== "trueFalse") return [];
  const halfPts = Math.max(24, profile.fontSizePt * 2);
  const font =
    '<w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/>';
  const rPrNormal = `<w:rPr>${font}<w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr>`;
  const rPrBold = `<w:rPr>${font}<w:b/><w:bCs/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr>`;
  const isTrueFalse = mixed.type === "trueFalse";
  const items = isTrueFalse ? mixed.assertions : mixed.options;

  const optionRuns = items.map((item, idx) => {
    const lbl = labelAt(idx, isTrueFalse);
    const suffix = isTrueFalse ? ")" : ".";
    const content = item.trim().replace(/^[A-Za-z]\s*[.):]\s*/, "");
    return `<w:r>${rPrBold}<w:t xml:space="preserve">${lbl}${suffix} </w:t></w:r><w:r>${rPrNormal}<w:t xml:space="preserve">${escapeXml(content)}</w:t></w:r>`;
  });

  return layoutOptionRunsIntoRows(optionRuns, profile, area);
}

function renderPlainMixedQuestion(
  mixed: MixedQuestion,
  profile: DocxLayoutProfile,
  area: OptionArea
): string[] {
  const halfPts = Math.max(24, profile.fontSizePt * 2);
  const lineSpacing = Math.max(240, profile.lineSpacing240);
  const font =
    '<w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/>';
  const rPrNormal = `<w:rPr>${font}<w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr>`;
  const rPrBold = `<w:rPr>${font}<w:b/><w:bCs/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr>`;
  const stemPPr = `<w:pPr><w:spacing w:before="${profile.stemBeforeTwips}" w:after="${profile.stemAfterTwips}" w:line="${lineSpacing}" w:lineRule="auto"/><w:ind w:left="0" w:right="0" w:firstLine="0"/><w:jc w:val="both"/></w:pPr>`;

  const stemLines = mixed.stem.split(/\r?\n/);
  const blocks: string[] = [];
  const firstStemLine = stemLines[0] ?? "";
  blocks.push(
    `<w:p>${stemPPr}<w:r>${rPrBold}<w:t xml:space="preserve">Câu ${mixed.number}. </w:t></w:r><w:r>${rPrNormal}<w:t xml:space="preserve">${escapeXml(firstStemLine)}</w:t></w:r></w:p>`
  );
  for (const extra of stemLines.slice(1)) {
    if (extra.trim() !== "") {
      blocks.push(
        `<w:p>${stemPPr}<w:r>${rPrNormal}<w:t xml:space="preserve">${escapeXml(extra)}</w:t></w:r></w:p>`
      );
    }
  }
  blocks.push(...renderPlainOptionsBlocks(mixed, profile, area));
  return blocks;
}

function renderEditedOptionsWithSourceStem(
  source: TemplateQuestion,
  mixed: MixedQuestion,
  profile: DocxLayoutProfile,
  area: OptionArea
): string[] {
  const blocks = source.blocks;
  if (blocks.length === 0) return renderPlainMixedQuestion(mixed, profile, area);
  const isTrueFalse = mixed.type === "trueFalse";
  let firstOptionIndex = blocks.length;
  for (let i = 1; i < blocks.length; i++) {
    if (isOptionOrAssertionText(visibleText(blocks[i]), isTrueFalse)) {
      firstOptionIndex = i;
      break;
    }
  }
  const stemBlocks = blocks.slice(0, firstOptionIndex);
  const splitFirst = splitStemIfContainsImage(stemBlocks[0]);
  if (splitFirst.length > 1) {
    stemBlocks[0] = replacingQuestionNumber(splitFirst[0], mixed.number, profile);
    splitFirst.slice(1).forEach((extra, idx) => {
      stemBlocks.splice(1 + idx, 0, cleanStemParagraph(extra, profile));
    });
  } else {
    stemBlocks[0] = replacingQuestionNumber(stemBlocks[0], mixed.number, profile);
  }
  for (let i = 1; i < stemBlocks.length; i++) {
    stemBlocks[i] = cleanStemParagraph(stemBlocks[i], profile);
  }
  return [...stemBlocks, ...renderPlainOptionsBlocks(mixed, profile, area)];
}

function splitRunAtLabels(runXML: string, trueFalse: boolean): string[] {
  const runCloseIdx = runXML.lastIndexOf("</w:r>");
  if (runCloseIdx === -1) return [runXML];
  const runOpen = runXML.match(/<w:r\b[^>]*>/)?.[0] ?? "<w:r>";

  let rPr = "";
  let bodyStart = runXML.indexOf(">") + 1;
  const rPrM = runXML.slice(0, runCloseIdx).match(RPR_BLOCK_REGEX_SINGLE);
  if (rPrM && rPrM.index !== undefined) {
    rPr = rPrM[0];
    bodyStart = rPrM.index + rPrM[0].length;
  }
  if (bodyStart > runCloseIdx) return [runXML];

  const inner = runXML.slice(bodyStart, runCloseIdx);
  const textMatches = Array.from(inner.matchAll(T_TAG_CAPTURE_REGEX));
  if (textMatches.length === 0) return [runXML];

  const labelRegex = trueFalse ? SPLIT_LABEL_TF_REGEX : SPLIT_LABEL_MC_REGEX;
  let needsSplit = false;
  for (const tm of textMatches) {
    const decoded = unescapeXml(tm[1]);
    labelRegex.lastIndex = 0;
    let lm: RegExpExecArray | null;
    while ((lm = labelRegex.exec(decoded)) !== null) {
      const capOffset = lm.index + lm[0].length - lm[1].length;
      if (!isPrecededByDegreeOrUnit(decoded, capOffset)) {
        needsSplit = true;
        break;
      }
      if (lm[0].length === 0) labelRegex.lastIndex++;
    }
    if (needsSplit) break;
  }
  if (!needsSplit) return [runXML];

  const runs: string[] = [];
  let currentBody = "";
  let cursor = 0;

  for (const tm of textMatches) {
    if (tm.index === undefined) continue;
    if (tm.index > cursor) currentBody += inner.slice(cursor, tm.index);
    const decoded = unescapeXml(tm[1]);
    labelRegex.lastIndex = 0;
    const labelMatches: Array<{ splitIdx: number }> = [];
    let lm: RegExpExecArray | null;
    while ((lm = labelRegex.exec(decoded)) !== null) {
      const capOffset = lm.index + lm[0].length - lm[1].length;
      if (!isPrecededByDegreeOrUnit(decoded, capOffset)) {
        labelMatches.push({ splitIdx: capOffset });
      }
      if (lm[0].length === 0) labelRegex.lastIndex++;
    }
    let lastIdx = 0;
    for (const { splitIdx } of labelMatches) {
      if (splitIdx > lastIdx) {
        currentBody += `<w:t xml:space="preserve">${escapeXml(decoded.slice(lastIdx, splitIdx))}</w:t>`;
      }
      if (currentBody !== "") {
        runs.push(`${runOpen}${rPr}${currentBody}</w:r>`);
        currentBody = "";
      }
      lastIdx = splitIdx;
    }
    if (lastIdx < decoded.length) {
      currentBody += `<w:t xml:space="preserve">${escapeXml(decoded.slice(lastIdx))}</w:t>`;
    }
    cursor = tm.index + tm[0].length;
  }
  if (cursor < inner.length) currentBody += inner.slice(cursor);
  if (currentBody !== "") runs.push(`${runOpen}${rPr}${currentBody}</w:r>`);
  return runs.length === 0 ? [runXML] : runs;
}

const RPR_BLOCK_REGEX_SINGLE = /<w:rPr\b[^>]*>[\s\S]*?<\/w:rPr>/;

function splitCombinedParagraphRuns(block: string, trueFalse: boolean): string {
  const paragraphEnd = block.lastIndexOf("</w:p>");
  if (paragraphEnd === -1) return block;
  const pPrM = block.match(PPR_BLOCK_REGEX);
  const pPrEnd = pPrM && pPrM.index !== undefined ? pPrM.index + pPrM[0].length : 0;
  const prefix = block.slice(0, pPrEnd);
  const body = block.slice(pPrEnd, paragraphEnd);
  const suffix = block.slice(paragraphEnd);

  const matches = Array.from(body.matchAll(RUN_BLOCK_REGEX));
  if (matches.length === 0) return block;

  const newRuns: string[] = [];
  let lastIndex = 0;
  for (const m of matches) {
    if (m.index === undefined) continue;
    if (m.index > lastIndex) newRuns.push(body.slice(lastIndex, m.index));
    newRuns.push(...splitRunAtLabels(m[0], trueFalse));
    lastIndex = m.index + m[0].length;
  }
  if (lastIndex < body.length) newRuns.push(body.slice(lastIndex));
  return prefix + newRuns.join("") + suffix;
}

function extractParagraphsFromTable(tableXML: string): string[] {
  const regex = /<\/?(?:w:p)(?:\s[^<>]*?)?\/?>/g;
  let depth = 0;
  let startIdx: number | null = null;
  const paragraphs: string[] = [];
  let m: RegExpExecArray | null;
  while ((m = regex.exec(tableXML)) !== null) {
    const token = m[0];
    if (token.startsWith("</")) {
      if (depth > 0) depth--;
      if (depth === 0 && startIdx !== null) {
        paragraphs.push(tableXML.slice(startIdx, m.index + token.length));
        startIdx = null;
      }
    } else if (token.endsWith("/>")) {
      if (depth === 0) paragraphs.push(token);
    } else {
      if (depth === 0) startIdx = m.index;
      depth++;
    }
  }
  return paragraphs;
}

function choiceText(xml: string, trueFalse: boolean): { label: string; content: string } | null {
  const text = visibleText(xml).trim();
  const regex = trueFalse ? CHOICE_TEXT_TF_REGEX : CHOICE_TEXT_MC_REGEX;
  const m = text.match(regex);
  if (!m) return null;
  return { label: m[1], content: m[2] };
}

function reorderedOptionTable(
  tableXML: string,
  sourceIndices: number[],
  trueFalse: boolean,
  fontHalfPoints = 24
): string | null {
  const regex = /<\/?(w:tc)(?:\s[^<>]*?)?\/?>/g;
  let depth = 0;
  let cellStart: number | null = null;
  const cellRanges: Array<[number, number]> = [];
  let m: RegExpExecArray | null;
  while ((m = regex.exec(tableXML)) !== null) {
    const token = m[0];
    if (token.startsWith("</")) {
      if (depth > 0) depth--;
      if (depth === 0 && cellStart !== null) {
        cellRanges.push([cellStart, m.index + token.length]);
        cellStart = null;
      }
    } else if (!token.endsWith("/>")) {
      if (depth === 0) cellStart = m.index;
      depth++;
    }
  }

  interface OptionCell {
    range: [number, number];
    label: string;
    prefix: string;
    body: string;
  }
  const optionCells: OptionCell[] = [];
  for (const range of cellRanges) {
    const cellXML = tableXML.slice(range[0], range[1]);
    const cellText = visibleText(cellXML).trim();
    if (!cellText) continue;
    if (trueFalse) {
      if (extractTrueFalseAssertions(cellText, [], true).length !== 1) return null;
    } else {
      if (extractMultipleChoiceOptions(cellText, []).length !== 1) return null;
    }
    const choice = choiceText(cellXML, trueFalse);
    if (!choice) return null;

    let bodyStart = -1;
    const tcPrEnd = cellXML.indexOf("</w:tcPr>");
    const tcPrSelf = cellXML.indexOf("<w:tcPr/>");
    if (tcPrEnd !== -1) bodyStart = tcPrEnd + "</w:tcPr>".length;
    else if (tcPrSelf !== -1) bodyStart = tcPrSelf + "<w:tcPr/>".length;
    else {
      const openEnd = cellXML.indexOf(">");
      if (openEnd !== -1) bodyStart = openEnd + 1;
    }
    const closeStart = cellXML.lastIndexOf("</w:tc>");
    if (bodyStart === -1 || closeStart === -1 || bodyStart > closeStart) return null;

    const prefix = cellXML.slice(0, bodyStart);
    const body = stripAnswerFormatting(cellXML.slice(bodyStart, closeStart));
    optionCells.push({ range, label: choice.label, prefix, body });
  }

  if (
    optionCells.length !== sourceIndices.length ||
    !sourceIndices.every((idx) => idx >= 0 && idx < optionCells.length)
  ) {
    return null;
  }

  const sortedByLabel = [...optionCells].sort((a, b) =>
    trueFalse
      ? a.label.toLowerCase().localeCompare(b.label.toLowerCase())
      : a.label.toUpperCase().localeCompare(b.label.toUpperCase())
  );

  let result = tableXML;
  for (let newIdx = optionCells.length - 1; newIdx >= 0; newIdx--) {
    const targetSlot = optionCells[newIdx];
    const srcCell = sortedByLabel[sourceIndices[newIdx]];
    const lbl = labelAt(newIdx, trueFalse);
    const updatedBody = replacingChoiceLabel(srcCell.body, lbl, trueFalse, fontHalfPoints);
    result =
      result.slice(0, targetSlot.range[0]) +
      targetSlot.prefix +
      updatedBody +
      "</w:tc>" +
      result.slice(targetSlot.range[1]);
  }
  return result;
}

function hasVisual(xml: string): boolean {
  return /<w:drawing\b|<m:oMath\b|<w:pict\b|<w:object\b/.test(xml);
}

function startingLabel(xml: string, trueFalse: boolean): string | null {
  const label = visibleText(xml).match(trueFalse ? OPT_START_TF_REGEX : OPT_START_MC_REGEX)?.[1];
  return label ? (trueFalse ? label.toLowerCase() : label.toUpperCase()) : null;
}

/** Adds what `extra` holds to the end of `paragraph`, on a new line if it is more text. */
function joiningParagraphs(paragraph: string, extra: string): string {
  const end = paragraph.lastIndexOf("</w:p>");
  const extraEnd = extra.lastIndexOf("</w:p>");
  if (end === -1 || extraEnd === -1) return paragraph;
  const runs = extra
    .slice(extra.indexOf(">") + 1, extraEnd)
    .replace(PPR_BLOCK_REGEX, "")
    .replace(/<w:pPr\b[^>]*\/>/, "");
  const label = visibleText(paragraph).trim();
  const isLabelOnly = label.length <= 2 && !hasVisual(paragraph);
  const lineBreak = isLabelOnly || visibleText(extra).trim() === "" ? "" : "<w:r><w:br/></w:r>";
  return paragraph.slice(0, end) + lineBreak + runs + paragraph.slice(end);
}

/**
 * Takes the options out of a table, one paragraph each. Null when they cannot
 * be told apart, or when a cell holds something that only stays in place there.
 */
function optionParagraphsFromTable(tableXML: string, trueFalse: boolean): string[] | null {
  if (tableXML.indexOf("<w:tbl>", 1) !== -1 || tableXML.indexOf("<w:tbl ", 1) !== -1) return null;
  if (tableXML.includes("<wp:anchor") || /position\s*:\s*absolute/i.test(tableXML)) return null;

  const options: string[] = [];
  const unlabelled: string[] = [];
  for (const cell of tableXML.match(TC_BLOCK_REGEX) ?? []) {
    let isInOption = false;
    let loose = "";
    for (const paragraph of extractParagraphsFromTable(cell)) {
      if (visibleText(paragraph).trim() === "" && !hasVisual(paragraph)) continue;
      if (startingLabel(paragraph, trueFalse) !== null) {
        options.push(paragraph);
        isInOption = true;
      } else if (isInOption) {
        options.push(joiningParagraphs(options.pop() ?? "", paragraph));
      } else {
        loose = loose === "" ? paragraph : joiningParagraphs(loose, paragraph);
      }
    }
    if (loose !== "") unlabelled.push(loose);
  }
  if (options.length === 0) return null;
  if (unlabelled.length === 0) return options;

  // Labels in cells of their own: the content is beside, above or below them.
  const isLabelOnly = (xml: string) => visibleText(xml).trim().length <= 2 && !hasVisual(xml);
  if (unlabelled.length !== options.length || !options.every(isLabelOnly)) return null;
  return options.map((option, index) => joiningParagraphs(option, unlabelled[index]));
}

/** Splits paragraphs into options; `rest` is the pictures that stand after or between them. */
function extractOptionData(
  optionBlocks: string[],
  trueFalse: boolean,
  expectedCount: number
): { segments: OptionSegment[]; rest: string[] } {
  const startRegex = trueFalse ? OPT_START_TF_REGEX : OPT_START_MC_REGEX;
  const singleRegex = trueFalse ? OPT_SINGLE_TF_REGEX : OPT_SINGLE_MC_REGEX;
  const punctRegex = trueFalse ? /^\s*[:\)\.]/ : /^\s*[:.]/;
  const allSegments: OptionSegment[] = [];
  const rest: string[] = [];

  // With each option in a paragraph of its own, a later "A." or "B." is part of
  // its text, as in "xe A nặng hơn xe B."
  const order = trueFalse ? "abcd" : "ABCD";
  const paragraphLabels = optionBlocks.map((b) => startingLabel(b, trueFalse) ?? "").join("");
  const isOnePerParagraph = paragraphLabels === order.slice(0, expectedCount);

  for (const originalBlock of optionBlocks) {
    if (visibleText(originalBlock).trim() === "") {
      if (hasVisual(originalBlock)) rest.push(originalBlock);
      continue;
    }
    if (originalBlock.startsWith("<w:tbl")) continue;
    const block = isOnePerParagraph ? originalBlock : splitCombinedParagraphRuns(originalBlock, trueFalse);
    const paragraphEnd = block.lastIndexOf("</w:p>");
    if (paragraphEnd === -1) continue;

    const pPrMatch = block.match(PPR_BLOCK_REGEX);
    const pPr = pPrMatch ? pPrMatch[0] : "<w:pPr/>";

    const runMatches = Array.from(block.slice(0, paragraphEnd).matchAll(RUN_BLOCK_REGEX));
    const runsWithText: Array<{ start: number; end: number; text: string }> = [];
    for (const rm of runMatches) {
      if (rm.index === undefined) continue;
      const run = rm[0];
      const texts = Array.from(run.matchAll(T_TAG_CAPTURE_REGEX)).map((tm) => unescapeXml(tm[1]));
      runsWithText.push({ start: rm.index, end: rm.index + run.length, text: texts.join("") });
    }

    const optStarts: number[] = [];
    const optLabels: string[] = [];
    for (let i = 0; i < runsWithText.length; i++) {
      if (isOnePerParagraph && optStarts.length > 0) break;
      const item = runsWithText[i];
      const t = item.text;
      const m = t.match(startRegex);
      if (m) {
        optStarts.push(item.start);
        optLabels.push(trueFalse ? m[1].toLowerCase() : m[1].toUpperCase());
      } else {
        const sm = t.match(singleRegex);
        if (sm && i + 1 < runsWithText.length && punctRegex.test(runsWithText[i + 1].text)) {
          optStarts.push(item.start);
          optLabels.push(trueFalse ? sm[1].toLowerCase() : sm[1].toUpperCase());
        }
      }
    }

    for (let i = 0; i < optStarts.length; i++) {
      const start = optStarts[i];
      const nextStart = i + 1 < optStarts.length ? optStarts[i + 1] : paragraphEnd;
      const cleaned = cleanOptionRuns(block.slice(start, nextStart));
      allSegments.push({ label: optLabels[i], pPr, runs: cleaned });
    }
  }
  return { segments: allSegments, rest };
}

function normalizeOptionSpacingInContainer(xml: string, profile: DocxLayoutProfile): string {
  if (!profile.forceUniformFontSize) return xml;
  const lineSpacing = Math.max(240, profile.lineSpacing240);
  let result = xml.replace(SPACING_TAG_REGEX, "").replace(KEEP_TAG_REGEX, "");
  const spacingTag = `<w:spacing w:before="${profile.optionBeforeTwips}" w:after="${profile.optionAfterTwips}" w:line="${lineSpacing}" w:lineRule="auto"/>`;
  result = result.replace(/<\/w:pPr>/g, `${spacingTag}</w:pPr>`);
  if (result.includes("<w:pPr")) {
    result = result.replace(PPR_SELF_CLOSE_REGEX, `<w:pPr>${spacingTag}</w:pPr>`);
  }
  return result;
}

function splitCombinedChoiceParagraph(
  xml: string,
  sourceIndices: number[],
  trueFalse: boolean,
  fontHalfPoints: number
): string[] | null {
  const labelRegex = trueFalse ? SPLIT_CHOICE_TF_REGEX : SPLIT_CHOICE_MC_REGEX;
  const paragraphEnd = xml.indexOf("</w:p>");
  if (paragraphEnd === -1) return null;

  const optionStarts: number[] = [];
  for (const match of xml.slice(0, paragraphEnd).matchAll(RUN_BLOCK_REGEX)) {
    if (match.index === undefined) continue;
    const textMatch = match[0].match(/<w:t(?:\s+[^>]*)?>([\s\S]*?)<\/w:t>/);
    if (!textMatch) continue;
    const value = unescapeXml(textMatch[1]);
    if (labelRegex.test(value)) optionStarts.push(match.index);
  }
  if (
    optionStarts.length < sourceIndices.length ||
    !sourceIndices.every((idx) => idx >= 0 && idx < optionStarts.length) ||
    optionStarts.length === 0
  ) {
    return null;
  }

  const withoutTabs = (v: string) => v.replace(TAB_RUN_STRIP_REGEX, "");
  const prefix = withoutTabs(xml.slice(0, optionStarts[0]));
  const segments: string[] = [];
  for (const index of sourceIndices) {
    const start = optionStarts[index];
    const nextStart = optionStarts.find((s) => s > start) ?? paragraphEnd;
    const sourceSegment = withoutTabs(xml.slice(start, nextStart));
    const lbl = labelAt(segments.length, trueFalse);
    segments.push(`${prefix}${replacingChoiceLabel(sourceSegment, lbl, trueFalse, fontHalfPoints)}</w:p>`);
  }
  return segments;
}

function isAnswerKeyText(text: string): boolean {
  const trimmed = text.trim();
  if (!trimmed) return false;
  return ANSWER_KEY_PREFIX_REGEX.test(trimmed) || ANSWER_KEY_NUMBER_REGEX.test(trimmed);
}

function renderQuestion(
  question: TemplateQuestion,
  mixed: MixedQuestion,
  profile: DocxLayoutProfile,
  area: OptionArea
): string[] {
  const blocks = question.blocks;
  if (blocks.length === 0) return [];

  if (mixed.type === "essay") {
    const essayBlocks = [...blocks];
    essayBlocks[0] = replacingQuestionNumber(essayBlocks[0], mixed.number, profile);
    for (let i = 1; i < essayBlocks.length; i++) {
      essayBlocks[i] = cleanStemParagraph(essayBlocks[i], profile);
    }
    return essayBlocks;
  }

  if (mixed.type === "shortAnswer") {
    const resultBlocks: string[] = [];
    blocks.forEach((block, idx) => {
      const t = visibleText(block).trim();
      if (idx === 0) {
        const splitFirst = splitStemIfContainsImage(block);
        if (splitFirst.length > 1) {
          resultBlocks.push(replacingQuestionNumber(splitFirst[0], mixed.number, profile));
          for (const extra of splitFirst.slice(1)) {
            resultBlocks.push(cleanStemParagraph(extra, profile));
          }
        } else {
          resultBlocks.push(replacingQuestionNumber(block, mixed.number, profile));
        }
      } else if (!isAnswerKeyText(t)) {
        resultBlocks.push(cleanStemParagraph(block, profile));
      }
    });
    return resultBlocks;
  }

  const isTrueFalse = mixed.type === "trueFalse";
  const desiredOptions = isTrueFalse ? mixed.assertions : mixed.options;
  const sourceIndices = isTrueFalse ? mixed.sourceAssertionIndices : mixed.sourceOptionIndices;

  let firstOptionIndex = blocks.length;
  for (let i = 1; i < blocks.length; i++) {
    if (isOptionOrAssertionText(visibleText(blocks[i]), isTrueFalse)) {
      firstOptionIndex = i;
      break;
    }
  }
  const stemBlocks = blocks.slice(0, firstOptionIndex);
  const rawOptionBlocks = blocks.slice(firstOptionIndex);

  const splitFirst = splitStemIfContainsImage(stemBlocks[0]);
  if (splitFirst.length > 1) {
    stemBlocks[0] = replacingQuestionNumber(splitFirst[0], mixed.number, profile);
    splitFirst.slice(1).forEach((extra, idx) => {
      stemBlocks.splice(1 + idx, 0, cleanStemParagraph(extra, profile));
    });
  } else {
    stemBlocks[0] = replacingQuestionNumber(stemBlocks[0], mixed.number, profile);
  }
  for (let i = 1; i < stemBlocks.length; i++) {
    stemBlocks[i] = cleanStemParagraph(stemBlocks[i], profile);
  }

  if (desiredOptions.length === 0 || rawOptionBlocks.length === 0) {
    return [...stemBlocks, ...rawOptionBlocks];
  }

  const halfPts = Math.max(24, profile.fontSizePt * 2);
  const isTable = (xml: string) => xml.startsWith("<w:tbl");
  const optionBlocks: string[] = [];
  for (const raw of rawOptionBlocks) {
    const block = stripAnswerFormatting(raw);
    if (!isTable(block) || (visibleText(block).trim() === "" && hasVisual(block))) {
      optionBlocks.push(block);
      continue;
    }
    const paragraphs = optionParagraphsFromTable(block, isTrueFalse);
    if (paragraphs === null && rawOptionBlocks.length === 1 && sourceIndices.length === desiredOptions.length) {
      const updatedTable = reorderedOptionTable(raw, sourceIndices, isTrueFalse, halfPts);
      if (updatedTable !== null) {
        return [...stemBlocks, normalizeOptionSpacingInContainer(updatedTable, profile)];
      }
    }
    optionBlocks.push(...(paragraphs ?? extractParagraphsFromTable(block)));
  }
  if (optionBlocks.length === 0) return [...stemBlocks, ...rawOptionBlocks];

  const { segments, rest } = extractOptionData(optionBlocks, isTrueFalse, desiredOptions.length);
  if (
    segments.length === desiredOptions.length &&
    sourceIndices.length === desiredOptions.length &&
    sourceIndices.every((idx) => idx >= 0 && idx < segments.length)
  ) {
    const sortedSegments = [...segments].sort((a, b) =>
      isTrueFalse
        ? a.label.toLowerCase().localeCompare(b.label.toLowerCase())
        : a.label.toUpperCase().localeCompare(b.label.toUpperCase())
    );
    const relabelledOptions: string[] = [];
    sourceIndices.forEach((srcIdx, newIdx) => {
      const seg = sortedSegments[srcIdx];
      const lbl = labelAt(newIdx, isTrueFalse);
      relabelledOptions.push(replacingChoiceLabel(seg.runs, lbl, isTrueFalse, halfPts));
    });

    const rows = layoutOptionRunsIntoRows(relabelledOptions, profile, area);
    const pictures = rest.map((block) => (isTable(block) ? block : cleanStemParagraph(block, profile)));
    return [...stemBlocks, ...rows, ...pictures];
  }

  const choiceBlocks: Array<{ index: number; label: string; content: string }> = [];
  blocks.forEach((blk, index) => {
    const choice = choiceText(blk, isTrueFalse);
    if (choice) {
      choiceBlocks.push({ index, label: choice.label, content: normalizedContent(choice.content) });
    }
  });

  if (
    choiceBlocks.length === 1 &&
    sourceIndices.length === desiredOptions.length &&
    sourceIndices.some((v, idx) => v !== idx)
  ) {
    const split = splitCombinedChoiceParagraph(
      stripAnswerFormatting(blocks[choiceBlocks[0].index]),
      sourceIndices,
      isTrueFalse,
      halfPts
    );
    if (split) {
      const output = [...blocks];
      output.splice(
        choiceBlocks[0].index,
        1,
        ...split.map((s) => normalizeOptionSpacingInContainer(s, profile))
      );
      if (output.length > 0) {
        output[0] = replacingQuestionNumber(output[0], mixed.number, profile);
      }
      return output;
    }
  }

  if (choiceBlocks.length < desiredOptions.length || choiceBlocks.length === 0) {
    return [...stemBlocks, ...optionBlocks.map((o) => normalizeOptionSpacingInContainer(o, profile))];
  }

  const insertionIndex = choiceBlocks[0].index;
  let available = [...choiceBlocks];
  const reordered: string[] = [];
  for (let index = 0; index < desiredOptions.length; index++) {
    const option = desiredOptions[index];
    let found: { index: number; label: string; content: string };
    if (
      sourceIndices.length === desiredOptions.length &&
      index < sourceIndices.length &&
      sourceIndices[index] >= 0 &&
      sourceIndices[index] < choiceBlocks.length
    ) {
      found = choiceBlocks[sourceIndices[index]];
      available = available.filter((a) => a.index !== found.index);
    } else {
      const wanted = choiceText(option, isTrueFalse);
      if (!wanted) {
        return [...stemBlocks, ...optionBlocks.map((o) => normalizeOptionSpacingInContainer(o, profile))];
      }
      const wantedNorm = normalizedContent(wanted.content);
      const foundIdx = available.findIndex((a) => a.content === wantedNorm);
      if (foundIdx === -1) {
        return [...stemBlocks, ...optionBlocks.map((o) => normalizeOptionSpacingInContainer(o, profile))];
      }
      found = available.splice(foundIdx, 1)[0];
    }
    const lbl = labelAt(index, isTrueFalse);
    const updatedOption = replacingChoiceLabel(
      stripAnswerFormatting(blocks[found.index]),
      lbl,
      isTrueFalse,
      halfPts
    );
    reordered.push(normalizeOptionSpacingInContainer(updatedOption, profile));
  }

  const choiceIndices = new Set(choiceBlocks.map((c) => c.index));
  const output: string[] = [];
  blocks.forEach((blk, index) => {
    if (index === insertionIndex) output.push(...reordered);
    if (!choiceIndices.has(index)) {
      output.push(
        index === 0
          ? replacingQuestionNumber(blk, mixed.number, profile)
          : cleanStemParagraph(blk, profile)
      );
    }
  });
  return output;
}

function wordsOf(text: string): Set<string> {
  const plain = text.normalize("NFC").replace(/\[Công thức\]/g, " ").toLowerCase();
  return new Set(plain.match(/[\p{L}\p{N}]+/gu) ?? []);
}

const templateWords = new WeakMap<TemplateQuestion, Set<string>>();

/** How much of their wording two questions share, from 0 to 1. */
function likeness(question: TemplateQuestion, words: Set<string>): number {
  let own = templateWords.get(question);
  if (!own) {
    own = wordsOf(question.blocks.map((block) => visibleText(block)).join(" "));
    templateWords.set(question, own);
  }
  if (own.size === 0 || words.size === 0) return 0;
  let shared = 0;
  for (const word of words) if (own.has(word)) shared += 1;
  return (2 * shared) / (own.size + words.size);
}

/** Below this, two questions only have everyday words in common. */
const MIN_LIKENESS = 0.5;

/**
 * The question of the source file that a mixed question was imported from. Its
 * place in the part is only a hint: should the import have read one question more
 * or less than there is here, every later one would be printed with the answer key
 * of its neighbour.
 */
function sourceQuestion(questions: TemplateQuestion[], mixed: MixedQuestion): TemplateQuestion | null {
  const expected = mixed.sourceOrderInPart;
  const words = wordsOf([mixed.stem, ...mixed.options, ...mixed.assertions].join(" "));
  let best: TemplateQuestion | null = null;
  let bestLikeness = 0;
  let bestDistance = 0;
  questions.forEach((question, index) => {
    const score = likeness(question, words);
    const distance = Math.abs(index - expected);
    if (score > bestLikeness || (score === bestLikeness && distance < bestDistance)) {
      best = question;
      bestLikeness = score;
      bestDistance = distance;
    }
  });
  if (bestLikeness >= MIN_LIKENESS) return best;
  // A question made of pictures alone has no words to go by.
  return words.size <= 4 ? (questions[expected] ?? null) : null;
}

export function renderTemplateBody(
  body: string,
  variant: MixedVariant | null,
  info: ExamExportInfo,
  code: number,
  profile: DocxLayoutProfile = PRESERVE_TEMPLATE_PROFILE,
  sectionXML: string | null = null,
  preparsedTemplate: TemplateBody | null = null,
  sourceTextSizePt: number | null = null
): string {
  const halfPts = Math.max(24, profile.fontSizePt * 2);
  const stripManualBreaks = info.pageFitMode === "fit4A4Pages" || profile.forceUniformFontSize;
  const area: OptionArea = {
    widthTwips: columnTextWidth(sectionXML ?? defaultA4SectionXML(profile)),
    textSizePt: sourceTextSizePt ?? profile.fontSizePt,
  };

  const finalize = (rawXml: string) =>
    appendingEndMarker(
      resizeStudentInfoTable(
        normalizeTypography(
          cleanExamFormatting(
            ensureExamHeader(
              replacingHeaderFields(rawXml, info, code),
              info,
              code,
              PENDING_PAGE_COUNT,
              halfPts
            ),
            PENDING_PAGE_COUNT,
            false,
            stripManualBreaks
          ),
          profile
        )
      ),
      halfPts
    );

  if (!variant) return finalize(body);

  const template = preparsedTemplate ?? parseTemplateBody(body);
  if (!template.parts.some((p) => p.questions.length > 0)) {
    return finalize(body);
  }

  const variantPartOrder = uniquePreservingOrder(variant.questions.map((q) => q.part));
  const orderedParts = [
    ...variantPartOrder
      .map((name) => template.parts.find((p) => samePart(p.name, name)))
      .filter((p): p is TemplatePart => Boolean(p)),
    ...template.parts.filter((p) => !variantPartOrder.some((name) => samePart(name, p.name))),
  ];

  const chunks: string[] = [];
  if (stripManualBreaks) {
    const trimmedLeading = [...template.leadingBlocks];
    while (
      trimmedLeading.length > 0 &&
      isPureBlankParagraph(trimmedLeading[trimmedLeading.length - 1])
    ) {
      trimmedLeading.pop();
    }
    chunks.push(...trimmedLeading);
  } else {
    chunks.push(...template.leadingBlocks);
  }

  orderedParts.forEach((part, partIndex) => {
    if (stripManualBreaks) {
      chunks.push(...cleanPartLeadingBlocks(part.leadingBlocks, partIndex === 0, profile));
    } else {
      chunks.push(...part.leadingBlocks);
    }
    const mapped = variant.questions.filter((q) => samePart(q.part, part.name));
    // The import counts through all parts of the same name.
    const questionsOfPart = template.parts
      .filter((other) => samePart(other.name, part.name))
      .flatMap((other) => other.questions);
    const selectedQuestions: MixedQuestion[] =
      mapped.length > 0
        ? mapped
        : part.questions.map((q) => ({
            id: randomUUID(),
            sourceNumber: q.sourceNumber,
            number: q.sourceNumber,
            part: part.name,
            type: "multipleChoice",
            stem: "",
            options: [],
            assertions: [],
            answerText: "",
            sourceOptionIndices: [],
            sourceAssertionIndices: [],
            sourcePart: part.name,
            sourceOrderInPart: -1,
            hasContentEdits: false,
            hasStemEdits: false,
          }));

    for (const mixedQuestion of selectedQuestions) {
      let source: TemplateQuestion | null = null;
      if (mixedQuestion.sourceOrderInPart >= 0) {
        source = sourceQuestion(questionsOfPart, mixedQuestion);
      } else {
        source =
          part.questions.find((q) => q.sourceNumber === mixedQuestion.sourceNumber) ??
          (mixedQuestion.sourceNumber - 1 >= 0 &&
          mixedQuestion.sourceNumber - 1 < part.questions.length
            ? part.questions[mixedQuestion.sourceNumber - 1]
            : null);
      }

      if (mixedQuestion.hasContentEdits) {
        if (!mixedQuestion.hasStemEdits && source) {
          chunks.push(
            ...renderEditedOptionsWithSourceStem(source, mixedQuestion, profile, area)
          );
        } else {
          chunks.push(...renderPlainMixedQuestion(mixedQuestion, profile, area));
        }
        continue;
      }

      if (source) {
        const blocks = renderQuestion(source, mixedQuestion, profile, area);
        chunks.push(...(profile.dropsBlankParagraphs ? blocks.filter((b) => !isPureBlankParagraph(b)) : blocks));
      } else {
        chunks.push(...renderPlainMixedQuestion(mixedQuestion, profile, area));
      }
    }
  });

  const xml = removingTrailingPageBreakParagraphs(chunks.join(""));
  const closingNotes = normalizeTypography(
    cleanExamFormatting(template.closingNotes.join(""), PENDING_PAGE_COUNT, false, stripManualBreaks),
    profile
  );
  return finalize(xml) + closingNotes;
}

function footerRelationships(relationships: string): Array<{ id: string; target: string }> {
  const matches = Array.from(relationships.matchAll(FOOTER_REL_TAG_REGEX));
  const result: Array<{ id: string; target: string }> = [];
  for (const m of matches) {
    const id = stringAttribute("Id", m[0]);
    const target = stringAttribute("Target", m[0]);
    if (id && target) result.push({ id, target });
  }
  return result;
}

function preferredFooterRelationship(
  footers: Array<{ id: string; target: string }>,
  sectionXML: string
): { id: string; target: string } | null {
  const m = sectionXML.match(FOOTER_DEFAULT_REF_REGEX);
  if (m) {
    const found = footers.find((f) => f.id === m[1]);
    if (found) return found;
  }
  return footers[0] ?? null;
}

function maxRelationshipNumber(xml: string): number {
  let max = 0;
  for (const m of xml.matchAll(MAX_REL_ID_REGEX)) {
    const num = parseInt(m[1], 10);
    if (!Number.isNaN(num) && num > max) max = num;
  }
  return max;
}

function generatedFooter(
  code: number,
  rightTabPosition: number,
  pageCount = 4,
  fontHalfPoints = 24
): string {
  const halfPts = Math.max(24, fontHalfPoints);
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:p><w:pPr><w:tabs><w:tab w:val="right" w:pos="${rightTabPosition}"/></w:tabs><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/><w:jc w:val="left"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr><w:t>Mã đề ${code}</w:t><w:tab/></w:r><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr><w:t xml:space="preserve">Trang </w:t></w:r><w:fldSimple w:instr="PAGE"><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr><w:t>1</w:t></w:r></w:fldSimple><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr><w:t>/</w:t></w:r><w:fldSimple w:instr="SECTIONPAGES"><w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr><w:t>${pageCount}</w:t></w:r></w:fldSimple></w:p></w:ftr>`;
}

function movingRightTab(footer: string, position: number): string {
  const matches = Array.from(footer.matchAll(RIGHT_TAB_REGEX)).reverse();
  let result = footer;
  for (const m of matches) {
    if (m.index === undefined) continue;
    let tab = m[0];
    if (TAB_POS_ATTR_REGEX.test(tab)) {
      tab = tab.replace(TAB_POS_ATTR_REGEX, () => `w:pos="${position}"`);
    } else if (!tab.includes("w:pos=") && tab.endsWith("/>")) {
      tab = `${tab.slice(0, -2)} w:pos="${position}"/>`;
    }
    result = result.slice(0, m.index) + tab + result.slice(m.index + m[0].length);
  }
  return result;
}

function replacingPageFooter(
  footer: string,
  code: number,
  rightTabPosition: number,
  pageCount = 4,
  fontHalfPoints = 24
): string {
  const folded = foldVietnamese(footer);
  if (
    !folded.includes("ma de") ||
    (!folded.includes("instrtext") && !folded.includes("fldsimple")) ||
    !folded.includes("page")
  ) {
    return generatedFooter(code, rightTabPosition, pageCount, fontHalfPoints);
  }
  let withCode = replaceExamCode(footer, code).replace(/NUMPAGES/g, "SECTIONPAGES");
  withCode = withCode.replace(
    FLD_SIMPLE_SECTION_REPLACE_REGEX,
    (_m, p1, _p2, p3) => `${p1}${pageCount}${p3}`
  );
  return movingRightTab(withCode, rightTabPosition);
}

function ensureBodyExamPageCount(xml: string, pageCount = 4, fontHalfPoints = 24): string {
  const halfPts = Math.max(24, fontHalfPoints);
  const pageCountRun = `<w:r><w:rPr><w:i/><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="${halfPts}"/></w:rPr><w:t>(Đề thi có ${pageCount} trang)</w:t></w:r>`;

  const markerIdx = xml.indexOf("(Đề thi có");
  if (markerIdx !== -1) {
    const prefix = xml.slice(0, markerIdx);
    const runMatches = Array.from(prefix.matchAll(RUN_OPEN_REGEX));
    const lastRun = runMatches[runMatches.length - 1];
    if (lastRun && lastRun.index !== undefined) {
      const trangIdx = xml.indexOf("trang)", markerIdx);
      if (trangIdx !== -1) {
        const runEnd = xml.indexOf("</w:r>", trangIdx + "trang)".length);
        if (runEnd !== -1) {
          return (
            xml.slice(0, lastRun.index) + pageCountRun + xml.slice(runEnd + "</w:r>".length)
          );
        }
      }
      const pEnd = xml.indexOf("</w:p>", markerIdx);
      if (pEnd !== -1) {
        return xml.slice(0, lastRun.index) + pageCountRun + xml.slice(pEnd);
      }
    }
  }

  FIRST_TABLE_REGEX.lastIndex = 0;
  const firstTableMatch = FIRST_TABLE_REGEX.exec(xml);
  if (firstTableMatch) {
    const tableXML = firstTableMatch[0];
    const tableText = foldVietnamese(visibleText(tableXML));
    if (
      tableText.includes("nam hoc") ||
      tableText.includes("truong") ||
      tableText.includes("de kiem tra")
    ) {
      for (const rm of tableXML.matchAll(RUN_BLOCK_REGEX)) {
        if (rm.index !== undefined && DASH_TEXT_ONLY_REGEX.test(rm[0])) {
          const ins = rm.index + rm[0].length;
          const updatedTable =
            tableXML.slice(0, ins) + `<w:r><w:br/></w:r>${pageCountRun}` + tableXML.slice(ins);
          return (
            xml.slice(0, firstTableMatch.index) +
            updatedTable +
            xml.slice(firstTableMatch.index + tableXML.length)
          );
        }
      }
    }
  }
  return xml;
}

/** The exams of all codes in one layout. */
interface LaidOutExams {
  profile: DocxLayoutProfile;
  section: string;
  exams: string[];
}

function fitsFourPages({ exams, section, profile }: LaidOutExams, stylesXML: string): boolean {
  return exams.every((exam) => countExamPages(exam, section, profile, stylesXML) <= 4);
}

/**
 * Codes that fill their last page so well that another word processor would
 * start a new one, and show a different count than the one printed.
 */
function closeCalls({ exams, section, profile }: LaidOutExams, stylesXML: string): number {
  return exams.filter(
    (exam) =>
      countExamPages(exam, section, profile, stylesXML, PAGE_HEADROOM) !==
      countExamPages(exam, section, profile, stylesXML)
  ).length;
}

/**
 * The first candidate that keeps every code within four pages. An exam too long
 * even for the last one, set snugly, gets the first: with four pages out of
 * reach, small print would gain nothing.
 */
function chooseLayout(
  fitMode: ExamExportInfo["pageFitMode"],
  layOut: (profile: DocxLayoutProfile) => LaidOutExams,
  stylesXML: string
): LaidOutExams {
  let chosen: LaidOutExams | null = null;
  if (fitMode === "preserveTemplate") {
    chosen = layOut(PRESERVE_TEMPLATE_PROFILE);
  } else {
    const smallest = A4_FOUR_PAGE_CANDIDATES[A4_FOUR_PAGE_CANDIDATES.length - 1];
    for (const candidate of [...A4_FOUR_PAGE_CANDIDATES, snugProfile(smallest)]) {
      const layout = layOut(candidate);
      if (!fitsFourPages(layout, stylesXML)) continue;
      chosen = layout;
      break;
    }
  }
  const isWithinFour = chosen !== null && fitMode === "fit4A4Pages";
  chosen ??= layOut(A4_FOUR_PAGE_CANDIDATES[0]);

  const calls = closeCalls(chosen, stylesXML);
  if (calls === 0) return chosen;
  const snug = layOut(snugProfile(chosen.profile));
  if (isWithinFour && !fitsFourPages(snug, stylesXML)) return chosen;
  return closeCalls(snug, stylesXML) < calls ? snug : chosen;
}

function selectUniformTemplateProfile(opts: {
  body: string;
  parsedTemplate: TemplateBody;
  variants: MixedVariant[];
  codes: number[];
  info: ExamExportInfo;
  originalSection: string;
  stylesXML: string;
}): {
  profile: DocxLayoutProfile;
  renderedBodies: Array<{ code: number; body: string }>;
} {
  const { body, parsedTemplate, variants, codes, info, originalSection, stylesXML } = opts;
  const sourceTextSizePt = defaultTextSize(stylesXML);

  const layOut = (profile: DocxLayoutProfile): LaidOutExams => {
    const section = adjustedSectionProperties(originalSection, {
      footerID: "rId0",
      headerID: null,
      startsAtOne: true,
      profile,
      fitMode: info.pageFitMode,
    });
    const exams = codes.map((code) =>
      renderTemplateBody(
        body,
        variants.find((v) => v.code === code) ?? null,
        info,
        code,
        profile,
        section,
        parsedTemplate,
        sourceTextSizePt
      )
    );
    return { profile, section, exams };
  };

  const { profile, exams } = chooseLayout(info.pageFitMode, layOut, stylesXML);
  return { profile, renderedBodies: codes.map((code, i) => ({ code, body: exams[i] })) };
}

interface RenderedExam {
  code: number;
  body: string;
  pages: number;
}

interface TemplateExportContext {
  sourceZip: JSZip;
  prefix: string;
  originalSection: string;
  finalSuffixTail: string;
  relationshipsXML: string;
  allFooters: Array<{ id: string; target: string }>;
  primaryFooter: { id: string; target: string } | null;
  footerTarget: string;
  originalFooter: string;
  hasOriginalFirstHeader: boolean;
  hasOriginalDefaultHeader: boolean;
  hasOriginalTitlePg: boolean;
  profile: DocxLayoutProfile;
  info: ExamExportInfo;
  metricsSection: string;
  renderedBodies: RenderedExam[];
  summary: DocxExportLayoutSummary;
}

async function prepareTemplateExportContext(
  sourceBuffer: Uint8Array | ArrayBuffer,
  variants: MixedVariant[],
  info: ExamExportInfo
): Promise<TemplateExportContext> {
  const sourceZip = await JSZip.loadAsync(sourceBuffer);
  const docFile = sourceZip.file("word/document.xml");
  if (!docFile) {
    throw new Error("File Word mẫu không có phần nội dung hợp lệ.");
  }
  const original = await docFile.async("string");
  const bodyStartTag = "<w:body>";
  const bodyStartIdx = original.indexOf(bodyStartTag);
  const sectionStartIdx = bodyStartIdx !== -1 ? original.indexOf("<w:sectPr", bodyStartIdx + bodyStartTag.length) : -1;
  const bodyEndIdx = sectionStartIdx !== -1 ? original.indexOf("</w:body>", sectionStartIdx) : -1;
  if (bodyStartIdx === -1 || sectionStartIdx === -1 || bodyEndIdx === -1) {
    throw new Error("File Word mẫu không có phần nội dung hợp lệ.");
  }

  const prefix = original.slice(0, bodyStartIdx + bodyStartTag.length);
  const body = original.slice(bodyStartIdx + bodyStartTag.length, sectionStartIdx);
  const sectEndTag = "</w:sectPr>";
  const sectCloseIdx = original.indexOf(sectEndTag, sectionStartIdx);
  if (sectCloseIdx === -1) {
    throw new Error("Không đọc được cấu hình trang của file Word mẫu.");
  }
  const originalSection = original.slice(sectionStartIdx, sectCloseIdx + sectEndTag.length);
  const finalSuffixTail = original.slice(bodyEndIdx);

  const codes = variants.length === 0 ? [1201] : variants.map((v) => v.code);
  const relsFile = sourceZip.file("word/_rels/document.xml.rels");
  const relationshipsXML = relsFile ? await relsFile.async("string") : "";
  const allFooters = footerRelationships(relationshipsXML);
  const primaryFooter = preferredFooterRelationship(allFooters, originalSection);
  const footerTarget = primaryFooter?.target ?? "footer1.xml";
  const normalizedFooterEntry = posixNormalize(`word/${footerTarget}`);
  const originalFooterFile =
    normalizedFooterEntry.startsWith("word/") && !normalizedFooterEntry.includes("..")
      ? sourceZip.file(normalizedFooterEntry)
      : null;
  const originalFooter = originalFooterFile ? await originalFooterFile.async("string") : "";

  const hasOriginalFirstHeader = /<w:headerReference\b[^>]*w:type="first"/.test(originalSection);
  const hasOriginalDefaultHeader = /<w:headerReference\b[^>]*w:type="default"/.test(originalSection);
  const hasOriginalTitlePg = originalSection.includes("<w:titlePg");

  const stylesXML = (await sourceZip.file("word/styles.xml")?.async("string")) ?? "";
  const parsedTemplate = parseTemplateBody(body);
  const selected = selectUniformTemplateProfile({
    body,
    parsedTemplate,
    variants,
    codes,
    info,
    originalSection,
    stylesXML,
  });

  const metricsSection = adjustedSectionProperties(originalSection, {
    footerID: primaryFooter?.id ?? "rIdFooterDefault",
    headerID: null,
    startsAtOne: true,
    profile: selected.profile,
    fitMode: info.pageFitMode,
  });
  const fontHalfPoints = selected.profile.fontSizePt * 2;
  const renderedBodies = selected.renderedBodies.map((item): RenderedExam => {
    const body = ensureBodyExamPageCount(sanitizeDocumentBody(item.body), PENDING_PAGE_COUNT, fontHalfPoints);
    const pages = countExamPages(body, metricsSection, selected.profile, stylesXML);
    return { code: item.code, body: ensureBodyExamPageCount(body, pages, fontHalfPoints), pages };
  });

  const summary: DocxExportLayoutSummary = {
    layoutMode: info.pageFitMode,
    chosenFontSizePt: selected.profile.fontSizePt,
    variantEstimatedPages: renderedBodies.map(({ code, pages }) => ({ code, pages })),
    chosenProfile: selected.profile,
  };

  return {
    sourceZip,
    prefix,
    originalSection,
    finalSuffixTail,
    relationshipsXML,
    allFooters,
    primaryFooter,
    footerTarget,
    originalFooter,
    hasOriginalFirstHeader,
    hasOriginalDefaultHeader,
    hasOriginalTitlePg,
    profile: selected.profile,
    info,
    metricsSection,
    renderedBodies,
    summary,
  };
}

async function buildTemplateDocxBuffer(
  context: TemplateExportContext,
  renderedBodies: RenderedExam[]
): Promise<Uint8Array> {
  const outZip = new JSZip();
  const skipEntries = new Set<string>();
  for (const oldFooter of context.allFooters) {
    const oldEntry = posixNormalize(`word/${oldFooter.target}`);
    if (oldEntry.startsWith("word/") && !oldEntry.includes("..")) {
      skipEntries.add(oldEntry);
    }
    const oldFileName = posixBasename(oldFooter.target);
    skipEntries.add(`word/_rels/${oldFileName}.rels`);
  }

  const copyPromises: Array<Promise<void>> = [];
  context.sourceZip.forEach((relativePath, file) => {
    if (file.dir || skipEntries.has(relativePath)) return;
    copyPromises.push(
      file.async("uint8array").then((buf) => {
        outZip.file(relativePath, buf);
      })
    );
  });
  await Promise.all(copyPromises);

  const profile = context.profile;
  const info = context.info;
  const originalSection = context.originalSection;
  const footerTabPosition = rightTextMargin(context.metricsSection);

  const needBlankFirstHeader =
    !context.hasOriginalFirstHeader &&
    (context.hasOriginalTitlePg || !context.hasOriginalDefaultHeader);
  let nextRelNumber = maxRelationshipNumber(context.relationshipsXML) + 1;
  const footerEntries: Array<{ code: number; relationshipID: string; fileName: string }> = [];
  const headerEntries: Array<{ code: number; relationshipID: string; fileName: string }> = [];
  let additionalRelationships = "";

  const footerBase = posixBasename(context.footerTarget);
  const originalFooterRelsFile = context.sourceZip.file(`word/_rels/${footerBase}.rels`);
  const originalFooterRelsContent = originalFooterRelsFile
    ? await originalFooterRelsFile.async("string")
    : null;

  renderedBodies.forEach((item, index) => {
    const code = item.code;
    const relationshipID = `rId${nextRelNumber++}`;
    const fileName = `footer_mmix_${randomUUID().slice(0, 8)}_${index + 1}.xml`;
    footerEntries.push({ code, relationshipID, fileName });
    additionalRelationships += `<Relationship Id="${relationshipID}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="${fileName}"/>`;

    const footerXML = normalizeTypography(
      cleanExamFormatting(
        replacingPageFooter(
          context.originalFooter,
          code,
          footerTabPosition,
          item.pages,
          profile.fontSizePt * 2
        ),
        item.pages,
        false,
        false
      ),
      profile
    );
    outZip.file(`word/${fileName}`, footerXML);
    if (originalFooterRelsContent !== null) {
      outZip.file(`word/_rels/${fileName}.rels`, originalFooterRelsContent);
    }

    if (needBlankFirstHeader) {
      const headerRelID = `rId${nextRelNumber++}`;
      const headerFileName = `header_mmix_${randomUUID().slice(0, 8)}_${index + 1}.xml`;
      headerEntries.push({ code, relationshipID: headerRelID, fileName: headerFileName });
      additionalRelationships += `<Relationship Id="${headerRelID}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/header" Target="${headerFileName}"/>`;
      outZip.file(
        `word/${headerFileName}`,
        `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">${EMPTY_LINE_XML}</w:hdr>`
      );
    }
  });

  // In two-sided printing an exam with an odd number of pages would have the
  // next code on the back of its last sheet, so a blank page goes in between.
  const blankPageAfter = renderedBodies.map(
    (item, index) => index < renderedBodies.length - 1 && item.pages % 2 === 1
  );
  const blankPageCount = blankPageAfter.filter(Boolean).length;

  let blankPageRefs = "";
  let blankPageOverrides = "";
  if (blankPageCount > 0) {
    const kinds = [
      { kind: "header", root: "hdr" },
      { kind: "footer", root: "ftr" },
    ];
    for (const { kind, root } of kinds) {
      const relationshipID = `rId${nextRelNumber++}`;
      const fileName = `${kind}_mmix_${randomUUID().slice(0, 8)}_blank.xml`;
      additionalRelationships += `<Relationship Id="${relationshipID}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/${kind}" Target="${fileName}"/>`;
      blankPageOverrides += `<Override PartName="/word/${fileName}" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.${kind}+xml"/>`;
      for (const type of ["even", "default", "first"]) {
        blankPageRefs += `<w:${kind}Reference w:type="${type}" r:id="${relationshipID}"/>`;
      }
      outZip.file(
        `word/${fileName}`,
        `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:${root} xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">${EMPTY_LINE_XML}</w:${root}>`
      );
    }
  }

  let updatedRelationships = context.relationshipsXML.replace(
    "</Relationships>",
    `${additionalRelationships}</Relationships>`
  );
  for (const oldFooter of context.allFooters) {
    const escapedId = oldFooter.id.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    updatedRelationships = updatedRelationships.replace(
      new RegExp(`<Relationship\\b(?=[^>]*\\bId="${escapedId}")[^>]*\\/>`),
      ""
    );
  }
  outZip.file("word/_rels/document.xml.rels", updatedRelationships);

  const contentTypesFile = context.sourceZip.file("[Content_Types].xml");
  if (contentTypesFile) {
    let ctXML = await contentTypesFile.async("string");
    for (const oldFooter of context.allFooters) {
      const oldFileName = posixBasename(oldFooter.target);
      const partName = `/word/${escapeXml(oldFileName)}`.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
      ctXML = ctXML.replace(new RegExp(`<Override\\b(?=[^>]*PartName="${partName}")[^>]*\\/>`), "");
    }
    const footerOverrides = footerEntries
      .map(
        (f) =>
          `<Override PartName="/word/${escapeXml(f.fileName)}" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>`
      )
      .join("");
    const headerOverrides = headerEntries
      .map(
        (h) =>
          `<Override PartName="/word/${escapeXml(h.fileName)}" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml"/>`
      )
      .join("");
    ctXML = ctXML.replace("</Types>", `${footerOverrides}${headerOverrides}${blankPageOverrides}</Types>`);
    outZip.file("[Content_Types].xml", ctXML);
  }

  const settingsFile = context.sourceZip.file("word/settings.xml");
  if (settingsFile) {
    const settingsXML = (await settingsFile.async("string")).replace(UPDATE_FIELDS_TAG_REGEX, "");
    outZip.file("word/settings.xml", settingsXML);
  }

  const combinedChunks: string[] = [];
  renderedBodies.forEach((item, index) => {
    if (index > 0) {
      const prevFooter = footerEntries[index - 1];
      const prevHeaderID = headerEntries[index - 1]?.relationshipID ?? null;
      combinedChunks.push(
        sectionBreak(
          originalSection,
          prevFooter.relationshipID,
          prevHeaderID,
          profile,
          info.pageFitMode
        )
      );
      if (blankPageAfter[index - 1]) {
        combinedChunks.push(blankPageSection(context.metricsSection, blankPageRefs));
      }
    }
    combinedChunks.push(item.body);
  });

  const lastFooter =
    footerEntries[footerEntries.length - 1]?.relationshipID ??
    context.primaryFooter?.id ??
    "rIdFooterDefault";
  const lastHeader = headerEntries[headerEntries.length - 1]?.relationshipID ?? null;
  const finalSection = adjustedSectionProperties(originalSection, {
    footerID: lastFooter,
    headerID: lastHeader,
    startsAtOne: true,
    breakType: renderedBodies.length > 1 ? "oddPage" : null,
    profile,
    fitMode: info.pageFitMode,
  });

  outZip.file(
    "word/document.xml",
    context.prefix + combinedChunks.join("") + finalSection + context.finalSuffixTail
  );

  const appFile = context.sourceZip.file("docProps/app.xml");
  if (appFile) {
    const totalPages = renderedBodies.reduce((sum, item) => sum + item.pages, blankPageCount);
    const updatedApp = (await appFile.async("string")).replace(
      /<Pages>\d+<\/Pages>/,
      () => `<Pages>${totalPages}</Pages>`
    );
    outZip.file("docProps/app.xml", updatedApp);
  }

  return outZip.generateAsync({ type: "uint8array", compression: "DEFLATE" });
}

function plainVariantBodyXML(
  variant: MixedVariant,
  info: ExamExportInfo,
  profile: DocxLayoutProfile
): string {
  const halfPts = Math.max(24, profile.fontSizePt * 2);
  const lineSpacing = Math.max(240, profile.lineSpacing240);
  const p = (
    text: string,
    opts: {
      bold?: boolean;
      before?: number;
      after?: number;
      keepNext?: boolean;
      centered?: boolean;
    } = {}
  ) => {
    const keepTag = opts.keepNext ? "<w:keepNext/>" : "";
    const jcTag = opts.centered ? '<w:jc w:val="center"/>' : "";
    const pPr = `<w:pPr>${keepTag}<w:spacing w:before="${opts.before ?? 40}" w:after="${opts.after ?? 20}" w:line="${lineSpacing}" w:lineRule="auto"/>${jcTag}</w:pPr>`;
    const font =
      '<w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/>';
    const boldTag = opts.bold ? "<w:b/><w:bCs/>" : "";
    const rPr = `<w:rPr>${font}${boldTag}<w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr>`;
    return `<w:p>${pPr}<w:r>${rPr}<w:t xml:space="preserve">${escapeXml(text)}</w:t></w:r></w:p>`;
  };

  const paragraphs: string[] = [];
  if (info.school) paragraphs.push(p(info.school, { bold: true, before: 0, after: 0 }));
  if (info.group) paragraphs.push(p(info.group, { before: 0, after: 0 }));
  paragraphs.push(p(info.title, { bold: true, before: 0, after: 0 }));
  paragraphs.push(p(`Năm học: ${info.academicYear}`, { before: 0, after: 0 }));
  const classText = info.grade ? `    Lớp: ${info.grade}` : "";
  paragraphs.push(
    p(`Môn: ${printedSubject(info.subject)}${classText}    Thời gian làm bài: ${info.durationMinutes} phút`, {
      before: 0,
      after: 0,
    })
  );
  paragraphs.push(
    p("Họ và tên: ........................................................    SBD: ....................", {
      before: 0,
      after: 0,
    })
  );
  paragraphs.push(p(`MÃ ĐỀ ${variant.code}`, { bold: true, before: 20, after: 40, keepNext: true }));

  let currentPart = "";
  for (const question of variant.questions) {
    if (question.part !== currentPart) {
      currentPart = question.part;
      paragraphs.push(
        p(currentPart, {
          bold: true,
          before: profile.partHeaderBeforeTwips,
          after: profile.partHeaderAfterTwips,
          keepNext: true,
        })
      );
    }
    const stemLines = question.stem.split(/\r?\n/);
    paragraphs.push(
      p(`Câu ${question.number}. ${stemLines[0] ?? ""}`, {
        before: profile.stemBeforeTwips,
        after: profile.stemAfterTwips,
      })
    );
    for (const extra of stemLines.slice(1)) {
      if (extra.trim() !== "") {
        paragraphs.push(
          p(extra, { before: profile.stemBeforeTwips, after: profile.stemAfterTwips })
        );
      }
    }
    if (question.type === "multipleChoice") {
      for (const opt of question.options) {
        paragraphs.push(
          p(opt, { before: profile.optionBeforeTwips, after: profile.optionAfterTwips })
        );
      }
    } else if (question.type === "trueFalse") {
      for (const ass of question.assertions) {
        paragraphs.push(
          p(ass, { before: profile.optionBeforeTwips, after: profile.optionAfterTwips })
        );
      }
    } else if (question.type === "shortAnswer") {
      paragraphs.push(p("", { before: 0, after: profile.optionAfterTwips }));
    }
  }
  paragraphs.push(p("- HẾT -", { bold: true, before: 40, after: 0, centered: true }));
  return paragraphs.join("");
}

function selectUniformPlainProfile(
  variants: MixedVariant[],
  info: ExamExportInfo
): DocxLayoutProfile {
  const layOut = (profile: DocxLayoutProfile): LaidOutExams => ({
    profile,
    section: defaultA4SectionXML(profile),
    exams: variants.map((v) => plainVariantBodyXML(v, info, profile)),
  });
  return chooseLayout(info.pageFitMode, layOut, "").profile;
}

async function buildPlainDocxBuffer(
  variants: MixedVariant[],
  info: ExamExportInfo,
  profile: DocxLayoutProfile
): Promise<Uint8Array> {
  const a4SectPrBody = `<w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="${profile.marginTopTwips}" w:right="${profile.marginRightTwips}" w:bottom="${profile.marginBottomTwips}" w:left="${profile.marginLeftTwips}" w:header="${profile.headerTwips}" w:footer="${profile.footerTwips}" w:gutter="0"/><w:pgNumType w:fmt="decimal" w:start="1"/>`;
  const breakSection = sectionEndParagraph(`<w:sectPr><w:type w:val="oddPage"/>${a4SectPrBody}</w:sectPr>`);
  const blankPage = blankPageSection(a4SectPrBody);
  const chunks = variants.map((v, idx) => {
    const exam = plainVariantBodyXML(v, info, profile);
    if (idx === variants.length - 1) return exam;
    const isOdd = countExamPages(exam, a4SectPrBody, profile) % 2 === 1;
    return exam + breakSection + (isOdd ? blankPage : "");
  });
  const finalType = variants.length > 1 ? '<w:type w:val="oddPage"/>' : "";
  const docXML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>${chunks.join("")}<w:sectPr>${finalType}${a4SectPrBody}</w:sectPr></w:body></w:document>`;

  const zip = new JSZip();
  zip.file(
    "[Content_Types].xml",
    '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'
  );
  zip.file(
    "_rels/.rels",
    '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'
  );
  zip.file("word/document.xml", docXML);
  zip.file(
    "word/_rels/document.xml.rels",
    '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"></Relationships>'
  );
  return zip.generateAsync({ type: "uint8array", compression: "DEFLATE" });
}

export async function exportTemplateDocxWithReport(
  sourceBytes: Uint8Array | ArrayBuffer,
  variants: MixedVariant[],
  info: ExamExportInfo
): Promise<{ docx: Uint8Array; summary: DocxExportLayoutSummary }> {
  const context = await prepareTemplateExportContext(sourceBytes, variants, info);
  const docx = await buildTemplateDocxBuffer(context, context.renderedBodies);
  return { docx, summary: context.summary };
}

/**
 * Builds the full TNMaker package (combined DOCX, one DOCX per code, answer
 * XLSX and QR PNGs) in memory. When the original Word file is supplied it is
 * used as the layout template; otherwise a plain document is generated.
 */
export async function buildExportPackage(opts: {
  variants: MixedVariant[];
  sourceBytes: Uint8Array | ArrayBuffer | null;
  info: ExamExportInfo;
}): Promise<{ zip: Uint8Array; summary: DocxExportLayoutSummary; entries: string[] }> {
  const { variants, sourceBytes, info } = opts;
  const packageZip = new JSZip();
  let combinedSummary: DocxExportLayoutSummary;

  if (sourceBytes && sourceBytes.byteLength > 0) {
    const context = await prepareTemplateExportContext(sourceBytes, variants, info);
    combinedSummary = context.summary;

    const combinedBuf = await buildTemplateDocxBuffer(context, context.renderedBodies);
    packageZip.file("Đề gộp tất cả các mã đề.docx", combinedBuf);

    for (const item of context.renderedBodies) {
      const codeStr = item.code < 1000 ? String(item.code).padStart(3, "0") : String(item.code);
      const singleBuf = await buildTemplateDocxBuffer(context, [item]);
      packageZip.file(`Mã đề ${codeStr}.docx`, singleBuf);
    }
  } else {
    const profile = selectUniformPlainProfile(variants, info);
    combinedSummary = {
      layoutMode: info.pageFitMode,
      chosenFontSizePt: profile.fontSizePt,
      variantEstimatedPages: variants.map((v) => ({
        code: v.code,
        pages: countExamPages(plainVariantBodyXML(v, info, profile), defaultA4SectionXML(profile), profile),
      })),
      chosenProfile: profile,
    };
    const combinedBuf = await buildPlainDocxBuffer(variants, info, profile);
    packageZip.file("Đề gộp tất cả các mã đề.docx", combinedBuf);

    for (const variant of variants) {
      const codeStr = variant.code < 1000 ? String(variant.code).padStart(3, "0") : String(variant.code);
      const singleBuf = await buildPlainDocxBuffer([variant], info, profile);
      packageZip.file(`Mã đề ${codeStr}.docx`, singleBuf);
    }
  }

  const xlsxBuf = await exportAnswerXLSXBuffer(variants);
  packageZip.file("Đáp án.xlsx", xlsxBuf);

  const qrs = await generateTNMakerQRCodes(variants);
  for (const qr of qrs) {
    packageZip.file(qr.fileName, qr.data);
    packageZip.file(qr.legacyName, qr.data);
  }

  const entries = Object.keys(packageZip.files).sort();
  const zip = await packageZip.generateAsync({
    type: "uint8array",
    compression: "DEFLATE",
  });
  return { zip, summary: combinedSummary, entries };
}

export function defaultExamInfo(): ExamExportInfo {
  return {
    title: "ĐỀ KIỂM TRA THƯỜNG XUYÊN LẦN 1",
    school: "TRƯỜNG THCS VÀ THPT PHÚ TÂN",
    group: "TỔ LÝ - TIN",
    subject: "Vật lí",
    grade: "",
    academicYear: "2026 – 2027",
    durationMinutes: "45",
    pageFitMode: "fit4A4Pages",
  };
}
