import { gatheringOptions, OPTION_ATTRIBUTE } from "./optionBlocks";
import { fileStem, randomUUID } from "./platform";
import JSZip from "jszip";
import sax from "sax";
import { ImportedExamInfo, ImportedQuestionDraft, QuestionType, WordImportResult } from "./types";

export class WordImportError extends Error {
  constructor(
    public readonly code: "invalidDocument" | "missingDocumentXML" | "parserFailed",
    message: string
  ) {
    super(message);
    this.name = "WordImportError";
  }
}

export function foldVietnamese(text: string): string {
  return text
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/đ/g, "d")
    .replace(/Đ/g, "D")
    .toLowerCase();
}

export function isReddishColor(val: string): boolean {
  const v = val.trim().toLowerCase();
  if (v === "red" || v === "darkred" || v === "crimson" || v === "magenta" || v === "tomato") {
    return true;
  }
  if (v.length === 6 && /^[0-9a-f]{6}$/.test(v)) {
    const hex = parseInt(v, 16);
    const r = (hex >> 16) & 0xff;
    const g = (hex >> 8) & 0xff;
    const b = hex & 0xff;
    return r > 120 && r > g + 25 && r > b + 25;
  }
  return false;
}

export function isEssayInstruction(text: string): boolean {
  const folded = foldVietnamese(text);
  return folded.includes("tu luan") || folded.includes("trinh bay loi giai");
}

const QUESTION_PREFIX_REGEX = /^(?:Câu|Question|Bài)\s*(\d+)(?:\s*\([^)]*\))?\s*[:：.]\s*(.*)$/i;
const PART_DETECT_REGEX = /^(?:[ivx0-9a-d]+\s*[.)]\s*)?phan\s*([1-4]|iv|iii|ii|i)\b/i;
const ESSAY_FALLBACK_REGEX = /^(?:[ivx0-9a-d]+\s*[.)]\s*)?(?:phan\s+)?(?:tu\s+luan|bai\s+tap\s+tu\s+luan)\b/;
const SHORT_ANS_EXPLICIT_REGEX =
  /^(?:[A-D]\s*[:.]|(?:Đáp\s*án(?:\s*đúng)?|ĐÁP\s*ÁN(?:\s*ĐÚNG)?|DAP\s*AN(?:\s*DUNG)?|Đ\/?A|DA|Key|KEY|KQ|Kết\s*quả|KẾT\s*QUẢ|Trả\s*lời|TRẢ\s*LỜI)\s*[:：.-]?)\s*(.*)$/i;
const SHORT_ANS_NUMERIC_REGEX = /^-?\d+(?:[,.]\d+)?(?:\s*[a-zA-Z%°/]+)?$/;
// Not "Chọn câu đúng": \b would see a word end before the accented letter.
const MC_KEY_REGEX =
  /^(?:Đáp\s*án(?:\s*đúng)?|ĐÁP\s*ÁN(?:\s*ĐÚNG)?|DAP\s*AN(?:\s*DUNG)?|Đ\/?A|DA|Key|KEY|KQ|Chọn)\s*[:：.\-]?\s*(?:là\s+)?([A-D])(?![\p{L}\p{M}\p{N}])/iu;
/** "Chọn B." as an answer, in folded text; "Chọn phát biểu đúng" is part of a question. */
const CHOSEN_ANSWER_REGEX = /^chon\s*[:.]?\s*(?:[a-d]\s*(?:[.,;:)]|$)|-?\d)/;
const SHORT_ANS_UPPER_PREFIX_REGEX = /^([A-Z])\.\s*(.*)$/;
const FILENAME_GRADE_REGEX = /(?:K|Lớp\s*)(9|10|11|12)\b/i;
const ACADEMIC_YEAR_REGEX = /NĂM\s*HỌC\s*[:：]?\s*([0-9]{4}\s*[-–]\s*[0-9]{4})/i;
const DURATION_REGEX = /THỜI\s*GIAN\s*(?:LÀM\s*BÀI)?\s*[:：]?\s*(\d+)/i;
const SUBJECT_REGEX = /MÔN(?:\s*(?:HỌC|THI))?\s*[:：]?\s*([^\n]+?)(?=\s+THỜI\s*GIAN|$)/i;
const GRADE_REGEX = /(?:LỚP\s*)?(9|10|11|12)\b/;
const QUESTION_SPLIT_REGEX = /(?:^|[\n\r]|(?<=[.?!:;])\s+)(?=(?:Câu|Question|Bài)\s+\d+\s*[:：.])/gu;
const MC_START_REGEX = /^[A-D]\s*[:.]/;
const MC_LABEL_REGEX = /(?:^|[\s\t\n]+|(?<=[;)\],])|(?<=\p{Ll}\.))([A-D])\s*[:.]/gu;
const TF_LABEL_ALLOW_DOT_REGEX = /(?:^|[\s\t\n]+|(?<=[;)\],]))([a-d])\s*[\):.]/giu;
const TF_LABEL_NO_DOT_REGEX = /(?:^|[\s\t\n]+|(?<=[;)\],]))([a-d])\s*[\):]/giu;
const EMBEDDED_SAME_LINE_REGEX = /(?:^|[\n\r]|(?<=[.?!])\s+)(?:Câu|Question|Bài)\s+(\d+)\s*[:：.]/gu;

export function detectPart(text: string): { name: string; isEssay: boolean } | null {
  const trimmed = text.trim();
  if (/^(?:Câu|Question|Bài)\s*\d+\s*[:：.]/i.test(trimmed)) {
    return null;
  }
  const folded = foldVietnamese(trimmed);
  if (folded.length > 140) return null;
  const isEssay = folded.includes("tu luan") || folded.includes("trinh bay loi giai");
  const match = folded.match(PART_DETECT_REGEX);
  if (match) {
    const token = match[1].toLowerCase();
    let name: string;
    switch (token) {
      case "1":
      case "i":
        name = "Phần I";
        break;
      case "2":
      case "ii":
        name = "Phần II";
        break;
      case "3":
      case "iii":
        name = "Phần III";
        break;
      case "4":
      case "iv":
        name = "Phần IV";
        break;
      default:
        return null;
    }
    return { name, isEssay };
  }
  if (folded.length <= 80 && ESSAY_FALLBACK_REGEX.test(folded)) {
    return { name: "Phần IV", isEssay: true };
  }
  return null;
}

/** The line that closes an exam: "- HẾT -", "------ Hết ------", "HẾT./."... */
export function isEndMarker(text: string): boolean {
  return /^[^a-z0-9]*het(?:\s+de(?:\s+thi)?)?[^a-z0-9]*$/.test(foldVietnamese(text));
}

/** Notes to candidates printed below the end marker, as opposed to an answer key. */
export function isClosingNote(text: string): boolean {
  return /khong (?:duoc )?(?:su dung|mang|giai thich)|duoc su dung|(?:can bo|giao vien) coi|giam thi|ho (?:va )?ten|chu k[yi]|so bao danh/.test(
    foldVietnamese(text)
  );
}

export function isPartInstruction(text: string, hasActiveQuestion = false): boolean {
  const trimmed = text.trim();
  if (!trimmed) return false;
  if (/^(?:Câu|Question|Bài)\s*\d+\s*[:：.]/i.test(trimmed)) return false;
  if (/^[A-Da-d]\s*[\):.]/.test(trimmed)) return false;

  const folded = foldVietnamese(trimmed);
  const strongPatterns = [
    "thi sinh tra loi",
    "hoc sinh tra loi",
    "tra loi tu cau",
    "tu cau 1 den",
    "tu cau 1 den cau",
    "thi sinh trinh bay",
    "hoc sinh trinh bay",
    "trinh bay chi tiet loi giai",
    "trong moi y a), b)",
    "trong moi y a, b",
    "chon dung hoac sai",
    "chon dung/sai",
    "moi cau hoi thi sinh chi chon",
    "thi sinh chi chon mot phuong an",
    "chi chon mot phuong an",
    "thi sinh dien dap an",
    "thi sinh ghi dap an",
    "huong dan lam bai",
    "huong dan thi sinh",
    "phieu tra loi trac nghiem",
    "loi giai cac cau hoi",
  ];
  if (strongPatterns.some((p) => folded.includes(p))) return true;
  if (hasActiveQuestion) return false;

  const headerOnlyPatterns = [
    "trinh bay loi giai",
    "trinh bay chi tiet",
    "ghi cong thuc va don vi",
    "dung hoac sai",
    "chon mot phuong an",
    "dien dap an",
    "ghi dap an",
    "dien ket qua",
    "ghi ket qua",
    "phieu tra loi",
    "cac cau hoi sau",
    "cac cau hoi sau day",
    "luu y",
    "chu y",
  ];
  return headerOnlyPatterns.some((p) => folded.includes(p));
}

export function defaultQuestionType(part: string, text = "", isEssay = false): QuestionType {
  if (isEssay) return "essay";
  if (foldVietnamese(part).includes("tu luan")) return "essay";
  if (foldVietnamese(text).includes("tu luan")) return "essay";
  switch (part) {
    case "Phần I":
      return "multipleChoice";
    case "Phần II":
      return "trueFalse";
    case "Phần III":
      return "shortAnswer";
    case "Phần IV":
      return "essay";
    default:
      return "multipleChoice";
  }
}

export function isPrecededByDegreeOrUnit(text: string, index: number): boolean {
  let cursor = index;
  let hasNewlineOrTab = false;
  while (cursor > 0 && /\s/.test(text[cursor - 1])) {
    if (text[cursor - 1] === "\n" || text[cursor - 1] === "\r" || text[cursor - 1] === "\t") {
      hasNewlineOrTab = true;
    }
    cursor--;
  }
  if (cursor <= 0) return false;
  const spacesSkipped = index - cursor;
  const charBefore = text[cursor - 1];
  if ("°º℃℉".includes(charBefore)) return true;
  if (hasNewlineOrTab || spacesSkipped >= 2) return false;
  if ("0123456789".includes(charBefore)) return true;
  const prefix = text.slice(0, cursor).toLowerCase();
  // Require a leading digit so nouns like "Biên độ", "Tốc độ", "Nhiệt độ" at the end of option C don't hide option D.
  return /\d\s*(?:độ|do)$/.test(prefix);
}

function isMarkedChoice(
  label: string,
  rawContent: string,
  fullText: string,
  markedTexts: string[],
  trueFalse: boolean
): boolean {
  const normalizeSpaces = (s: string) => s.trim().replace(/\s+/g, " ");
  const normLabel = trueFalse ? label.toLowerCase() : label.toUpperCase();
  const normContent = normalizeSpaces(rawContent);
  const normFull = normalizeSpaces(fullText);
  const expectedPunct = trueFalse
    ? [`${normLabel})`, `${normLabel}.`, `${normLabel}:`]
    : [`${normLabel}.`, `${normLabel}:`];

  const matchesCandidate = (candidate: string): boolean => {
    const normM = normalizeSpaces(candidate);
    if (!normM) return false;
    const casedM = trueFalse ? normM.toLowerCase() : normM.toUpperCase();
    if (casedM === normLabel || expectedPunct.includes(casedM)) return true;
    if (normContent && normM.toLowerCase() === normContent.toLowerCase()) return true;
    if (normM.toLowerCase() === normFull.toLowerCase()) return true;
    if (expectedPunct.some((p) => casedM.startsWith(p))) {
      const tail = normalizeSpaces(normM.replace(/^[A-Za-z]\s*[:).]\s*/, ""));
      if (normContent && tail.toLowerCase() === normContent.toLowerCase()) return true;
    }
    return false;
  };

  if (markedTexts.some(matchesCandidate)) return true;
  if (markedTexts.length >= 2 && matchesCandidate(markedTexts.join(""))) return true;
  return false;
}

export function extractMultipleChoiceOptions(
  text: string,
  markedTexts: string[]
): Array<{ label: string; fullOption: string; isMarked: boolean }> {
  const textStripped = text.trim();
  if (!MC_START_REGEX.test(textStripped)) return [];

  const validMatches: Array<{ label: string; start: number; end: number }> = [];
  let lastLabelChar: string | null = null;

  MC_LABEL_REGEX.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = MC_LABEL_REGEX.exec(textStripped)) !== null) {
    const fullStart = m.index;
    const fullEnd = m.index + m[0].length;
    const lbl = m[1].toUpperCase();
    const labelStart = fullStart + m[0].indexOf(m[1]);
    const char = lbl[0];

    if (validMatches.length === 0) {
      if (fullStart === 0 || textStripped.slice(0, fullStart).trim() === "") {
        validMatches.push({ label: lbl, start: fullStart, end: fullEnd });
        lastLabelChar = char;
      }
    } else if (lastLabelChar && char > lastLabelChar) {
      if (!isPrecededByDegreeOrUnit(textStripped, labelStart)) {
        validMatches.push({ label: lbl, start: fullStart, end: fullEnd });
        lastLabelChar = char;
      }
    }
    if (m[0].length === 0) MC_LABEL_REGEX.lastIndex++;
  }

  if (validMatches.length === 0) return [];

  const results: Array<{ label: string; fullOption: string; isMarked: boolean }> = [];
  for (let i = 0; i < validMatches.length; i++) {
    const item = validMatches[i];
    const contentEnd = i + 1 < validMatches.length ? validMatches[i + 1].start : textStripped.length;
    const rawContent = textStripped.slice(item.end, contentEnd).trim();
    const meaningful = rawContent.replace(/^[ \t\r\n.,;:]+|[ \t\r\n.,;:]+$/g, "");
    if (i > 0 && meaningful === "") continue;

    const content = rawContent === "" ? "[Công thức]" : rawContent;
    const fullOption = `${item.label}. ${content}`;
    const isMarked = isMarkedChoice(item.label, rawContent, fullOption, markedTexts, false);
    results.push({ label: item.label, fullOption, isMarked });
  }
  return results;
}

/** The option in a paragraph that is known to hold just that one, and all of it. */
function wholeOption(
  label: string,
  text: string,
  markedTexts: string[]
): { label: string; fullOption: string; isMarked: boolean } {
  const trueFalse = label === label.toLowerCase();
  const rawContent = text.replace(/^\s*[A-Da-d]\s*[:.)]/, "").trim();
  const fullOption = `${label}${trueFalse ? ")" : "."} ${rawContent === "" ? "[Công thức]" : rawContent}`;
  // A mark on the label is one on the option, even if only its first line carries it.
  const markedStart = markedTexts.join("").trim();
  const isMarked =
    new RegExp(`^${label}\\s*[:.)]`).test(markedStart) ||
    isMarkedChoice(label, rawContent, fullOption, markedTexts, trueFalse);
  return { label, fullOption, isMarked };
}

export function extractTrueFalseAssertions(
  text: string,
  markedTexts: string[],
  allowDot = true
): Array<{ label: string; fullAssertion: string; isMarked: boolean }> {
  const textStripped = text.trim();
  const startRegex = allowDot ? /^[a-d]\s*[\):.]/ : /^[a-d]\s*[\):]/;
  if (!startRegex.test(textStripped)) return [];

  const regex = allowDot ? TF_LABEL_ALLOW_DOT_REGEX : TF_LABEL_NO_DOT_REGEX;
  regex.lastIndex = 0;
  const validMatches: Array<{ label: string; start: number; end: number }> = [];
  let lastLabelChar: string | null = null;
  let m: RegExpExecArray | null;

  while ((m = regex.exec(textStripped)) !== null) {
    const fullStart = m.index;
    const fullEnd = m.index + m[0].length;
    const lbl = m[1].toLowerCase();
    const labelStart = fullStart + m[0].indexOf(m[1]);
    const char = lbl[0];

    if (validMatches.length === 0) {
      if (fullStart === 0 || textStripped.slice(0, fullStart).trim() === "") {
        validMatches.push({ label: lbl, start: fullStart, end: fullEnd });
        lastLabelChar = char;
      }
    } else if (lastLabelChar && char > lastLabelChar) {
      if (!isPrecededByDegreeOrUnit(textStripped, labelStart)) {
        validMatches.push({ label: lbl, start: fullStart, end: fullEnd });
        lastLabelChar = char;
      }
    }
    if (m[0].length === 0) regex.lastIndex++;
  }

  if (validMatches.length === 0) return [];

  const results: Array<{ label: string; fullAssertion: string; isMarked: boolean }> = [];
  for (let i = 0; i < validMatches.length; i++) {
    const item = validMatches[i];
    const contentEnd = i + 1 < validMatches.length ? validMatches[i + 1].start : textStripped.length;
    const rawContent = textStripped.slice(item.end, contentEnd).trim();
    const meaningful = rawContent.replace(/^[ \t\r\n.,;:]+|[ \t\r\n.,;:]+$/g, "");
    if (i > 0 && meaningful === "") continue;

    const content = rawContent === "" ? "[Công thức]" : rawContent;
    const fullAssertion = `${item.label}) ${content}`;
    const isMarked = isMarkedChoice(item.label, rawContent, fullAssertion, markedTexts, true);
    results.push({ label: item.label, fullAssertion, isMarked });
  }
  return results;
}

interface ExtractedParagraph {
  text: string;
  relationshipIDs: string[];
  underlinedTexts: string[];
  hasAnswerMark: boolean;
  hasStrongAnswerMark: boolean;
  markedTexts: string[];
  hasNumPr: boolean;
  wasInlineSplit: boolean;
  /** Set when the paragraph holds one whole option and nothing else. */
  optionLabel?: string;
}

interface LineState {
  text: string;
  relationshipIDs: string[];
  underlinedTexts: string[];
  markedTexts: string[];
  hasAnswerMark: boolean;
  hasStrongAnswerMark: boolean;
}

interface ParagraphState {
  lines: LineState[];
  hasNumPr: boolean;
  optionLabel?: string;
}

interface RunMarkState {
  isUnderlined: boolean;
  isRed: boolean;
  isHighlighted: boolean;
}

function emptyLineState(): LineState {
  return {
    text: "",
    relationshipIDs: [],
    underlinedTexts: [],
    markedTexts: [],
    hasAnswerMark: false,
    hasStrongAnswerMark: false,
  };
}

function extractParagraphsFromDocumentXML(xmlString: string): ExtractedParagraph[] {
  const paragraphs: ExtractedParagraph[] = [];
  const paragraphStack: ParagraphState[] = [];
  const runStack: RunMarkState[] = [];
  let textBuffer = "";
  let fallbackDepth = 0;

  const appendText = (str: string) => {
    if (paragraphStack.length === 0) return;
    const p = paragraphStack[paragraphStack.length - 1];
    p.lines[p.lines.length - 1].text += str;
  };

  const parser = sax.parser(true, { trim: false, normalize: false, lowercase: false });

  parser.onopentag = (node) => {
    const name = node.name;
    const attrs = node.attributes as Record<string, string>;
    if (name === "mc:Fallback") {
      fallbackDepth++;
      return;
    }
    if (fallbackDepth > 0) return;

    if (name === "w:p") {
      paragraphStack.push({ lines: [emptyLineState()], hasNumPr: false, optionLabel: attrs[OPTION_ATTRIBUTE] });
    }
    if (name === "w:numPr" && paragraphStack.length > 0) {
      paragraphStack[paragraphStack.length - 1].hasNumPr = true;
    }
    if (name === "w:r") {
      runStack.push({ isUnderlined: false, isRed: false, isHighlighted: false });
    }
    if (name === "m:num") appendText("(");
    if (name === "m:den") appendText(")/(");
    if (name === "m:sub") appendText("_{");
    if (name === "m:sup") appendText("^{");
    if (name === "w:object" || name === "w:drawing") appendText(" [Công thức] ");
    if (name === "m:oMath") appendText(" ");

    if (name === "w:u" && runStack.length > 0 && paragraphStack.length > 0) {
      const val = (attrs["w:val"] ?? "single").toLowerCase();
      if (val !== "none") {
        runStack[runStack.length - 1].isUnderlined = true;
        const p = paragraphStack[paragraphStack.length - 1];
        p.lines[p.lines.length - 1].hasAnswerMark = true;
      }
    }
    if (name === "w:color" && attrs["w:val"] && runStack.length > 0 && paragraphStack.length > 0) {
      if (isReddishColor(attrs["w:val"])) {
        runStack[runStack.length - 1].isRed = true;
        const p = paragraphStack[paragraphStack.length - 1];
        const l = p.lines[p.lines.length - 1];
        l.hasAnswerMark = true;
        l.hasStrongAnswerMark = true;
      }
    }
    if (name === "w:highlight" && attrs["w:val"] && attrs["w:val"].toLowerCase() !== "none" && runStack.length > 0 && paragraphStack.length > 0) {
      runStack[runStack.length - 1].isHighlighted = true;
      const p = paragraphStack[paragraphStack.length - 1];
      const l = p.lines[p.lines.length - 1];
      l.hasAnswerMark = true;
      l.hasStrongAnswerMark = true;
    }
    if (name === "w:t" || name === "m:t") {
      textBuffer = "";
    }
    if (name === "a:blip" && attrs["r:embed"] && paragraphStack.length > 0) {
      const p = paragraphStack[paragraphStack.length - 1];
      p.lines[p.lines.length - 1].relationshipIDs.push(attrs["r:embed"]);
    }
    if (name === "v:imagedata" && attrs["r:id"] && paragraphStack.length > 0) {
      const p = paragraphStack[paragraphStack.length - 1];
      p.lines[p.lines.length - 1].relationshipIDs.push(attrs["r:id"]);
    }
    if (name === "w:br" && paragraphStack.length > 0) {
      const brType = (attrs["w:type"] ?? "").toLowerCase();
      if (brType !== "page" && brType !== "column") {
        paragraphStack[paragraphStack.length - 1].lines.push(emptyLineState());
      }
    }
    if (name === "w:cr" && paragraphStack.length > 0) {
      paragraphStack[paragraphStack.length - 1].lines.push(emptyLineState());
    }
  };

  parser.ontext = (text) => {
    if (fallbackDepth > 0) return;
    textBuffer += text;
  };

  parser.onclosetag = (name) => {
    if (name === "mc:Fallback") {
      if (fallbackDepth > 0) fallbackDepth--;
      return;
    }
    if (fallbackDepth > 0) return;

    if ((name === "w:t" || name === "m:t") && paragraphStack.length > 0) {
      const runText = textBuffer;
      appendText(runText);
      const p = paragraphStack[paragraphStack.length - 1];
      const l = p.lines[p.lines.length - 1];
      const run = runStack[runStack.length - 1];
      if (runText.trim() !== "") {
        if (run?.isUnderlined) {
          l.underlinedTexts.push(runText);
        }
        if (run?.isUnderlined || run?.isRed || run?.isHighlighted) {
          l.markedTexts.push(runText);
        }
      }
    }
    if (name === "w:r") {
      runStack.pop();
    }
    if (name === "m:den") appendText(")");
    if (name === "m:sub" || name === "m:sup") appendText("}");
    if (name === "w:p") {
      const finished = paragraphStack.pop();
      if (!finished) return;
      if (paragraphStack.length > 0) {
        const outer = paragraphStack[paragraphStack.length - 1];
        const l = outer.lines[outer.lines.length - 1];
        const nestedText = finished.lines
          .map((line) => line.text.trim())
          .filter(Boolean)
          .join(" ");
        if (nestedText) {
          l.text = l.text === "" ? nestedText : `${l.text} ${nestedText}`;
        }
        for (const line of finished.lines) {
          l.relationshipIDs.push(...line.relationshipIDs);
        }
      } else {
        let numPrAssigned = false;
        for (const line of finished.lines) {
          const text = line.text.trim();
          if (text !== "" || line.relationshipIDs.length > 0) {
            const applyNumPr = finished.hasNumPr && !numPrAssigned;
            numPrAssigned = true;
            paragraphs.push({
              text,
              relationshipIDs: line.relationshipIDs,
              underlinedTexts: line.underlinedTexts,
              hasAnswerMark: line.hasAnswerMark,
              hasStrongAnswerMark: line.hasStrongAnswerMark,
              markedTexts: line.markedTexts,
              hasNumPr: applyNumPr,
              wasInlineSplit: false,
              optionLabel: finished.optionLabel,
            });
          }
        }
      }
    }
    if (name === "w:tab") appendText("\t");
  };

  parser.onerror = () => {
    throw new WordImportError("parserFailed", "DTMix không thể phân tích cấu trúc file Word này.");
  };

  parser.write(xmlString).close();
  return paragraphs;
}

function extractRelationships(relsXML: string): Record<string, string> {
  if (!relsXML) return {};
  const map: Record<string, string> = {};
  const parser = sax.parser(true, { trim: false, normalize: false, lowercase: false });
  parser.onopentag = (node) => {
    if (node.name === "Relationship") {
      const attrs = node.attributes as Record<string, string>;
      if (attrs.Id && attrs.Target) {
        map[attrs.Id] = attrs.Target;
      }
    }
  };
  parser.onerror = () => {
    // Ignore malformed optional rels
  };
  parser.write(relsXML).close();
  return map;
}

/** Where a new question starts inside a paragraph. */
export function inlineQuestionStarts(text: string): number[] {
  QUESTION_SPLIT_REGEX.lastIndex = 0;
  const starts: number[] = [];
  let m: RegExpExecArray | null;
  while ((m = QUESTION_SPLIT_REGEX.exec(text)) !== null) {
    const start = m.index + m[0].length;
    if (start > 0 && start < text.length) starts.push(start);
    if (m[0].length === 0) QUESTION_SPLIT_REGEX.lastIndex++;
  }
  return starts;
}

function splitIntoSubParagraphs(extracted: ExtractedParagraph[]): ExtractedParagraph[] {
  const result: ExtractedParagraph[] = [];

  const filteredMarks = (chunk: string, p: ExtractedParagraph) => {
    const chunkLower = chunk.toLowerCase();
    const matchingMarks = p.markedTexts.filter((mark) => {
      const trimmed = mark.trim();
      return trimmed !== "" && chunkLower.includes(trimmed.toLowerCase());
    });
    const hasMark = matchingMarks.length > 0;
    return {
      marked: matchingMarks,
      hasMark,
      hasStrong: hasMark && p.hasStrongAnswerMark,
    };
  };

  for (const p of extracted) {
    if (p.optionLabel !== undefined) {
      result.push(p);
      continue;
    }
    const text = p.text;
    const splitPoints = inlineQuestionStarts(text);

    if (splitPoints.length > 0) {
      const chunks: string[] = [];
      let prev = 0;
      for (const nextIdx of splitPoints) {
        const chunk = text.slice(prev, nextIdx).trim();
        if (chunk) chunks.push(chunk);
        prev = nextIdx;
      }
      const lastChunk = text.slice(prev).trim();
      if (lastChunk) chunks.push(lastChunk);

      chunks.forEach((chunk, idx) => {
        const marks = filteredMarks(chunk, p);
        result.push({
          text: chunk,
          relationshipIDs: idx === 0 ? p.relationshipIDs : [],
          underlinedTexts: marks.marked,
          hasAnswerMark: marks.hasMark,
          hasStrongAnswerMark: marks.hasStrong,
          markedTexts: marks.marked,
          hasNumPr: idx === 0 ? p.hasNumPr : false,
          wasInlineSplit: true,
        });
      });
    } else if (text.includes("\n")) {
      const lines = text
        .split(/\r?\n/)
        .map((s) => s.trim())
        .filter(Boolean);
      if (lines.length > 1) {
        lines.forEach((line, idx) => {
          const marks = filteredMarks(line, p);
          result.push({
            text: line,
            relationshipIDs: idx === 0 ? p.relationshipIDs : [],
            underlinedTexts: marks.marked,
            hasAnswerMark: marks.hasMark,
            hasStrongAnswerMark: marks.hasStrong,
            markedTexts: marks.marked,
            hasNumPr: idx === 0 ? p.hasNumPr : false,
            wasInlineSplit: false,
          });
        });
      } else {
        result.push(p);
      }
    } else {
      result.push(p);
    }
  }
  return result;
}

function isHeaderParagraph(text: string, hasNumPr = false): boolean {
  if (hasNumPr) return false;
  if (isPartInstruction(text)) return true;
  if (detectPart(text) !== null) return true;
  const strippedDecor = text.replace(/^[\-–—_.*• \t\n\r]+|[\-–—_.*• \t\n\r]+$/g, "");
  if (!strippedDecor) return true;
  const upper = foldVietnamese(text).toUpperCase();
  const prefixes = [
    "TRUONG ",
    "TO ",
    "SO GD",
    "PHONG GD",
    "DE THI",
    "DE KIEM TRA",
    "(DE THI CO",
    "NAM HOC",
    "MON HOC",
    "MON:",
    "THOI GIAN",
    "HO VA TEN",
    "SO BAO DANH",
    "SBD:",
    "SBD ",
    "MA DE",
    "HOC KY",
    "HK1",
    "HK2",
    "BANG DAP AN",
    "HUONG DAN CHAM",
  ];
  return prefixes.some((prefix) => upper.includes(prefix));
}

function sortedOptions(options: string[]): string[] {
  if (options.length === 0) return [];
  const order: Record<string, number> = { A: 0, B: 1, C: 2, D: 3, E: 4 };
  const byLabel = new Map<string, string>();
  for (const opt of options) {
    const trimmed = opt.trim();
    if (!trimmed) continue;
    const lbl = trimmed[0].toUpperCase();
    if (!(lbl in order)) continue;
    const existing = byLabel.get(lbl);
    if (existing) {
      if (existing.includes("[Công thức]") || existing.length < opt.length) {
        byLabel.set(lbl, opt);
      }
    } else {
      byLabel.set(lbl, opt);
    }
  }
  return Array.from(byLabel.values()).sort((o1, o2) => {
    const k1 = o1.trim().slice(0, 1).toUpperCase();
    const k2 = o2.trim().slice(0, 1).toUpperCase();
    return (order[k1] ?? 99) - (order[k2] ?? 99);
  });
}

function extractExamInfo(paragraphs: string[]): ImportedExamInfo {
  const headerParagraphs: string[] = [];
  for (const paragraph of paragraphs) {
    if (foldVietnamese(paragraph).includes("phan i")) break;
    headerParagraphs.push(paragraph);
  }
  const header = headerParagraphs.join(" ");
  const upper = header.toUpperCase();
  const info: ImportedExamInfo = {
    school: "",
    group: "",
    title: "",
    subject: "",
    grade: "",
    academicYear: "",
    durationMinutes: "",
  };
  const headerLines = headerParagraphs
    .flatMap((p) => p.split(/\r?\n/))
    .map((s) => s.trim())
    .filter(Boolean);

  info.school = headerLines.find((l) => l.toUpperCase().startsWith("TRƯỜNG")) ?? "";
  info.group = headerLines.find((l) => l.toUpperCase().startsWith("TỔ")) ?? "";
  info.title = headerLines.find((l) => l.toUpperCase().includes("ĐỀ KIỂM TRA")) ?? "";

  const yearMatch = header.match(ACADEMIC_YEAR_REGEX);
  if (yearMatch) info.academicYear = yearMatch[1];

  const durMatch = header.match(DURATION_REGEX);
  if (durMatch) info.durationMinutes = durMatch[1];

  const subjMatch = header.match(SUBJECT_REGEX);
  if (subjMatch) info.subject = subjMatch[1].trim();

  if (!info.subject) {
    const line = headerLines.find((l) => l.toUpperCase().includes("MÔN"));
    if (line) {
      info.subject = line.replace(/^MÔN(?: HỌC| THI)?\s*[:：]?\s*/i, "");
    }
  }
  info.subject = info.subject.replace(/[\s\-–—,;]+$/, "");
  const gradeInSubject = info.subject.match(GRADE_REGEX);
  if (gradeInSubject) info.grade = gradeInSubject[1];
  if (!info.grade) {
    const gradeInUpper = upper.match(GRADE_REGEX);
    if (gradeInUpper) info.grade = gradeInUpper[1];
  }
  return info;
}

export async function parseDocxBuffer(buffer: Uint8Array | ArrayBuffer, fileName = ""): Promise<WordImportResult> {
  let zip: JSZip;
  try {
    zip = await JSZip.loadAsync(buffer);
  } catch {
    throw new WordImportError("invalidDocument", "File không phải là Word .docx hợp lệ.");
  }

  const docFile = zip.file("word/document.xml");
  if (!docFile) {
    throw new WordImportError("missingDocumentXML", "Không tìm thấy nội dung chính của file Word.");
  }
  const docXML = gatheringOptions(await docFile.async("string"));
  const relsFile = zip.file("word/_rels/document.xml.rels");
  const relsXML = relsFile ? await relsFile.async("string") : "";
  const relationships = extractRelationships(relsXML);

  const extracted = extractParagraphsFromDocumentXML(docXML);
  const subParagraphs = splitIntoSubParagraphs(extracted);
  const paragraphs = subParagraphs.map((p) => p.text);

  const drafts: ImportedQuestionDraft[] = [];
  const partQuestionCounts = new Map<string, number>();
  const sourcePartCounts = new Map<string, number>();
  let currentPart = "Phần I";
  let currentPartIsEssay = false;
  let currentDraft: ImportedQuestionDraft | null = null;
  let pendingMedia: string[] = [];
  // What follows the end marker belongs to no question, unless a new one starts.
  let isPastEnd = false;

  const appendDraft = (draftToAppend: ImportedQuestionDraft) => {
    const updated: ImportedQuestionDraft = {
      ...draftToAppend,
      options: sortedOptions(draftToAppend.options),
    };
    drafts.push(updated);
    partQuestionCounts.set(updated.part, (partQuestionCounts.get(updated.part) ?? 0) + 1);
    sourcePartCounts.set(updated.sourcePart, (sourcePartCounts.get(updated.sourcePart) ?? 0) + 1);
  };

  /**
   * Text above the first part or question, such as "Nội dung: …", starts a draft
   * because questions may be unnumbered; without any options it was none.
   */
  let unnumberedOpening: ImportedQuestionDraft | null = null;
  let hasSeenPartOrNumber = false;
  const isStrayHeaderText = (draft: ImportedQuestionDraft) =>
    draft === unnumberedOpening && draft.options.length === 0 && draft.assertions.length === 0;

  const mediaPathsFor = (relIDs: string[]): string[] =>
    relIDs
      .map((id) => relationships[id])
      .filter((t): t is string => Boolean(t))
      .map((target) => (target.startsWith("../") ? target.slice(3) : `word/${target}`));

  for (const extractedParagraph of subParagraphs) {
    const fullText = extractedParagraph.text.trim();
    // A picture can be anchored in front of "Câu 4." in the same paragraph.
    const textAfterObjects = fullText.replace(/^(?:\[Công thức\]\s*)+/, "");
    const text = QUESTION_PREFIX_REGEX.test(textAfterObjects) ? textAfterObjects : fullText;
    const paragraphMedia = mediaPathsFor(extractedParagraph.relationshipIDs);
    if (text === "") {
      if (paragraphMedia.length > 0 && !isPastEnd) {
        if (currentDraft) {
          currentDraft.mediaFileNames.push(...paragraphMedia);
        } else {
          pendingMedia.push(...paragraphMedia);
        }
      }
      continue;
    }

    const { optionLabel } = extractedParagraph;
    const qMatch = text.match(QUESTION_PREFIX_REGEX);
    if (qMatch) {
      const number = parseInt(qMatch[1], 10);
      if (!Number.isNaN(number)) {
        isPastEnd = false;
        if (currentDraft && !isStrayHeaderText(currentDraft)) appendDraft(currentDraft);
        hasSeenPartOrNumber = true;
        const orderInPart = sourcePartCounts.get(currentPart) ?? 0;
        const type: QuestionType = currentPartIsEssay
          ? "essay"
          : defaultQuestionType(currentPart, qMatch[2], currentPartIsEssay);
        currentDraft = {
          id: randomUUID(),
          number,
          part: currentPart,
          type,
          stem: qMatch[2],
          options: [],
          assertions: [],
          answerText: "",
          mediaFileNames: [...pendingMedia, ...paragraphMedia],
          sourcePart: currentPart,
          sourceOrderInPart: orderInPart,
          hasContentEdits: extractedParagraph.wasInlineSplit,
          hasStemEdits: extractedParagraph.wasInlineSplit,
        };
        pendingMedia = [];
        continue;
      }
    }

    const detected = detectPart(text);
    if (detected) {
      isPastEnd = false;
      if (currentDraft && !isStrayHeaderText(currentDraft)) appendDraft(currentDraft);
      currentDraft = null;
      hasSeenPartOrNumber = true;
      currentPart = detected.name;
      currentPartIsEssay = detected.isEssay;
      continue;
    }

    if (isEndMarker(text)) {
      isPastEnd = true;
      if (currentDraft) appendDraft(currentDraft);
      currentDraft = null;
    }
    if (isPastEnd) continue;

    if (isPartInstruction(text, currentDraft !== null)) {
      if (isEssayInstruction(text) && currentDraft === null) {
        currentPartIsEssay = true;
      } else if (
        isEssayInstruction(text) &&
        currentDraft &&
        currentDraft.options.length === 0 &&
        currentDraft.assertions.length === 0
      ) {
        currentPartIsEssay = true;
        currentDraft.type = "essay";
      }
      continue;
    }

    const lowercased = foldVietnamese(text);

    if (currentDraft?.type === "essay" || currentPartIsEssay) {
      if (currentDraft === null) {
        const nextNumber = (partQuestionCounts.get(currentPart) ?? 0) + 1;
        const orderInPart = sourcePartCounts.get(currentPart) ?? 0;
        currentDraft = {
          id: randomUUID(),
          number: nextNumber,
          part: currentPart,
          type: "essay",
          stem: text,
          options: [],
          assertions: [],
          answerText: "",
          mediaFileNames: [...pendingMedia, ...paragraphMedia],
          sourcePart: currentPart,
          sourceOrderInPart: orderInPart,
          hasContentEdits: extractedParagraph.wasInlineSplit,
          hasStemEdits: extractedParagraph.wasInlineSplit,
        };
        pendingMedia = [];
      } else {
        currentDraft.mediaFileNames.push(...paragraphMedia);
        if (extractedParagraph.wasInlineSplit) {
          currentDraft.hasContentEdits = true;
          currentDraft.hasStemEdits = true;
        }
        currentDraft.stem = currentDraft.stem === "" ? text : `${currentDraft.stem}\n${text}`;
      }
      continue;
    }

    if (currentDraft?.type === "shortAnswer" && optionLabel === undefined) {
      const saMatch = text.match(SHORT_ANS_EXPLICIT_REGEX);
      if (saMatch) {
        const cleanAns = saMatch[1].trim().replace(/^[:：.\- \t\n\r]+|[:：.\- \t\n\r]+$/g, "");
        if (cleanAns) {
          currentDraft.answerText = cleanAns;
          continue;
        }
      }
      if (extractedParagraph.hasAnswerMark && SHORT_ANS_NUMERIC_REGEX.test(text)) {
        currentDraft.answerText = text;
        continue;
      }
    }

    if (currentDraft?.type === "multipleChoice" && optionLabel === undefined) {
      const mcKeyMatch = text.match(MC_KEY_REGEX);
      if (mcKeyMatch) {
        currentDraft.answerText = mcKeyMatch[1].toUpperCase();
        continue;
      }
    }

    const mcOptions =
      optionLabel === undefined
        ? extractMultipleChoiceOptions(text, extractedParagraph.markedTexts)
        : optionLabel === optionLabel.toUpperCase()
          ? [wholeOption(optionLabel, text, extractedParagraph.markedTexts)]
          : [];
    const hasMCOptions =
      mcOptions.length > 0 &&
      (currentDraft?.type !== "shortAnswer" || mcOptions.length >= 3 || optionLabel !== undefined);
    if (hasMCOptions) {
      if (currentDraft === null) {
        const nextNumber = (partQuestionCounts.get(currentPart) ?? 0) + 1;
        const orderInPart = sourcePartCounts.get(currentPart) ?? 0;
        currentDraft = {
          id: randomUUID(),
          number: nextNumber,
          part: currentPart,
          type: "multipleChoice",
          stem: "",
          options: [],
          assertions: [],
          answerText: "",
          mediaFileNames: [...pendingMedia, ...paragraphMedia],
          sourcePart: currentPart,
          sourceOrderInPart: orderInPart,
          hasContentEdits: extractedParagraph.wasInlineSplit,
          hasStemEdits: extractedParagraph.wasInlineSplit,
        };
        pendingMedia = [];
      } else if (extractedParagraph.wasInlineSplit) {
        currentDraft.hasContentEdits = true;
        currentDraft.hasStemEdits = true;
      }
      currentDraft.type = "multipleChoice";
      for (const opt of mcOptions) {
        currentDraft.options.push(opt.fullOption);
        if (opt.isMarked) {
          currentDraft.answerText = opt.label;
        }
      }
      if (mcOptions.length === 1 && extractedParagraph.hasAnswerMark && currentDraft.answerText === "") {
        const contentLen = mcOptions[0].fullOption.length;
        const markedLen = extractedParagraph.markedTexts.join("").trim().length;
        const labelUpper = mcOptions[0].label.toUpperCase();
        const labelIsMarked = extractedParagraph.markedTexts.some((mt) => {
          const t = mt.trim().toUpperCase();
          return t === labelUpper || t.startsWith(`${labelUpper}.`) || t.startsWith(`${labelUpper}:`);
        });
        const strongCoversChoice =
          extractedParagraph.hasStrongAnswerMark && (labelIsMarked || markedLen * 2 >= contentLen);
        if (strongCoversChoice || markedLen * 3 >= contentLen * 2) {
          currentDraft.answerText = mcOptions[0].label;
        }
      }
      continue;
    }

    const allowDotAssertion = currentPart === "Phần II" || currentDraft?.type === "trueFalse";
    const tfAssertions =
      optionLabel === undefined
        ? extractTrueFalseAssertions(text, extractedParagraph.markedTexts, allowDotAssertion)
        : [wholeOption(optionLabel, text, extractedParagraph.markedTexts)].map((option) => ({
            label: option.label,
            fullAssertion: option.fullOption,
            isMarked: option.isMarked,
          }));
    if (tfAssertions.length > 0) {
      if (currentDraft === null) {
        const nextNumber = (partQuestionCounts.get(currentPart) ?? 0) + 1;
        const orderInPart = sourcePartCounts.get(currentPart) ?? 0;
        currentDraft = {
          id: randomUUID(),
          number: nextNumber,
          part: currentPart,
          type: "trueFalse",
          stem: "",
          options: [],
          assertions: [],
          answerText: "",
          mediaFileNames: [...pendingMedia, ...paragraphMedia],
          sourcePart: currentPart,
          sourceOrderInPart: orderInPart,
          hasContentEdits: extractedParagraph.wasInlineSplit,
          hasStemEdits: extractedParagraph.wasInlineSplit,
        };
        pendingMedia = [];
      } else if (extractedParagraph.wasInlineSplit) {
        currentDraft.hasContentEdits = true;
        currentDraft.hasStemEdits = true;
      }
      currentDraft.type = "trueFalse";
      for (const ass of tfAssertions) {
        currentDraft.assertions.push(ass.fullAssertion);
        if (ass.isMarked) {
          const existing = currentDraft.answerText.trim();
          const existingSet = new Set(
            existing
              .split(",")
              .map((s) => s.trim().toLowerCase())
              .filter(Boolean)
          );
          if (!existingSet.has(ass.label)) {
            currentDraft.answerText = existing === "" ? ass.label : `${existing}, ${ass.label}`;
          }
        }
      }
      continue;
    }

    if (currentDraft?.type === "shortAnswer") {
      const upperPrefixMatch = text.match(SHORT_ANS_UPPER_PREFIX_REGEX);
      if (upperPrefixMatch) {
        currentDraft.answerText = upperPrefixMatch[2].trim();
        continue;
      }
    }

    if (
      lowercased.startsWith("dap an:") ||
      lowercased.startsWith("da:") ||
      lowercased.startsWith("dap an la:") ||
      lowercased.startsWith("dap an dung:") ||
      lowercased.startsWith("dap an dung la:") ||
      lowercased.startsWith("huong dan:") ||
      CHOSEN_ANSWER_REGEX.test(lowercased)
    ) {
      const colonIdx = text.indexOf(":");
      if (currentDraft) {
        if (colonIdx >= 0) {
          // "Hướng dẫn:" on a line of its own does not take back a marked answer.
          currentDraft.answerText = text.slice(colonIdx + 1).trim() || currentDraft.answerText;
        } else if (CHOSEN_ANSWER_REGEX.test(lowercased)) {
          const ans = text.slice(5).trim();
          currentDraft.answerText = ans.slice(0, 1).toUpperCase();
        }
      }
      continue;
    }

    if (currentDraft?.type === "shortAnswer" && currentDraft.answerText === "" && extractedParagraph.markedTexts.length > 0) {
      const val = extractedParagraph.markedTexts.find((mt) => {
        const t = mt.trim();
        return t !== "" && !t.startsWith("Câu") && !t.startsWith("Question");
      });
      if (val) {
        currentDraft.answerText = val.trim();
      }
    }

    const currentIsComplete =
      currentDraft !== null &&
      (currentDraft.options.length > 0 || currentDraft.assertions.length > 0);

    // A picture below the options is part of the question above it.
    const isPictureOnly = text.replace(/\[Công thức\]/g, "").trim() === "";
    if (currentDraft && currentIsComplete && isPictureOnly && !extractedParagraph.hasNumPr) {
      currentDraft.mediaFileNames.push(...paragraphMedia);
      continue;
    }

    if (currentIsComplete || (extractedParagraph.hasNumPr && currentDraft !== null)) {
      if (currentDraft) appendDraft(currentDraft);
      const nextNumber = (partQuestionCounts.get(currentPart) ?? 0) + 1;
      const orderInPart = sourcePartCounts.get(currentPart) ?? 0;
      const type: QuestionType = currentPartIsEssay
        ? "essay"
        : defaultQuestionType(currentPart, text, currentPartIsEssay);
      currentDraft = {
        id: randomUUID(),
        number: nextNumber,
        part: currentPart,
        type,
        stem: text,
        options: [],
        assertions: [],
        answerText: "",
        mediaFileNames: [...pendingMedia, ...paragraphMedia],
        sourcePart: currentPart,
        sourceOrderInPart: orderInPart,
        hasContentEdits: extractedParagraph.wasInlineSplit,
        hasStemEdits: extractedParagraph.wasInlineSplit,
      };
      pendingMedia = [];
      continue;
    }

    if (currentDraft === null) {
      if (!isHeaderParagraph(text, extractedParagraph.hasNumPr)) {
        const nextNumber = (partQuestionCounts.get(currentPart) ?? 0) + 1;
        const orderInPart = sourcePartCounts.get(currentPart) ?? 0;
        const type: QuestionType = currentPartIsEssay
          ? "essay"
          : defaultQuestionType(currentPart, text, currentPartIsEssay);
        currentDraft = {
          id: randomUUID(),
          number: nextNumber,
          part: currentPart,
          type,
          stem: text,
          options: [],
          assertions: [],
          answerText: "",
          mediaFileNames: [...pendingMedia, ...paragraphMedia],
          sourcePart: currentPart,
          sourceOrderInPart: orderInPart,
          hasContentEdits: extractedParagraph.wasInlineSplit,
          hasStemEdits: extractedParagraph.wasInlineSplit,
        };
        if (drafts.length === 0 && !hasSeenPartOrNumber && !extractedParagraph.hasNumPr) {
          unnumberedOpening = currentDraft;
        }
        pendingMedia = [];
      }
      continue;
    }

    currentDraft.mediaFileNames.push(...paragraphMedia);
    if (extractedParagraph.wasInlineSplit) {
      currentDraft.hasContentEdits = true;
      currentDraft.hasStemEdits = true;
    }
    currentDraft.stem = currentDraft.stem === "" ? text : `${currentDraft.stem}\n${text}`;
  }

  if (currentDraft) {
    appendDraft(currentDraft);
  }
  if (paragraphs.length === 0) {
    throw new WordImportError("missingDocumentXML", "Không tìm thấy nội dung chính của file Word.");
  }

  const info = extractExamInfo(paragraphs);
  if (!info.grade && fileName) {
    const baseName = fileStem(fileName);
    const match = baseName.match(FILENAME_GRADE_REGEX);
    if (match) info.grade = match[1];
  }

  return { paragraphs, drafts, info };
}


export function hasMultipleQuestions(draft: ImportedQuestionDraft): boolean {
  EMBEDDED_SAME_LINE_REGEX.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = EMBEDDED_SAME_LINE_REGEX.exec(draft.stem)) !== null) {
    const foundNumber = parseInt(m[1], 10);
    if (!Number.isNaN(foundNumber) && foundNumber !== draft.number) {
      return true;
    }
    if (m[0].length === 0) EMBEDDED_SAME_LINE_REGEX.lastIndex++;
  }
  return false;
}

export function splitIfMultiple(
  draft: ImportedQuestionDraft
): [ImportedQuestionDraft, ImportedQuestionDraft] | null {
  EMBEDDED_SAME_LINE_REGEX.lastIndex = 0;
  let targetMatch: { index: number; secondNum: number; remaining: string } | null = null;
  let m: RegExpExecArray | null;
  while ((m = EMBEDDED_SAME_LINE_REGEX.exec(draft.stem)) !== null) {
    const foundNumber = parseInt(m[1], 10);
    if (!Number.isNaN(foundNumber) && foundNumber !== draft.number) {
      targetMatch = {
        index: m.index,
        secondNum: foundNumber,
        remaining: draft.stem.slice(m.index + m[0].length).trim(),
      };
      break;
    }
    if (m[0].length === 0) EMBEDDED_SAME_LINE_REGEX.lastIndex++;
  }
  if (!targetMatch) return null;

  const firstStem = draft.stem.slice(0, targetMatch.index).trim();
  const secondStem = targetMatch.remaining;

  const q1: ImportedQuestionDraft = {
    ...draft,
    stem: firstStem,
    options: [],
    assertions: [],
    answerText: "",
    sourceOrderInPart: -1,
    hasContentEdits: true,
    hasStemEdits: true,
  };
  if (q1.type === "multipleChoice") {
    const optMatch = firstStem.match(/(?:^|\n|\s{2,})A\s*[:.]/);
    if (optMatch && optMatch.index !== undefined) {
      const optTail = firstStem.slice(optMatch.index).trim();
      const extracted = extractMultipleChoiceOptions(optTail, []);
      if (extracted.length >= 2) {
        q1.options = extracted.map((e) => e.fullOption);
        q1.stem = firstStem.slice(0, optMatch.index).trim();
      }
    }
  }

  const q2: ImportedQuestionDraft = {
    id: randomUUID(),
    number: targetMatch.secondNum,
    part: draft.part,
    type: draft.type,
    stem: secondStem,
    options: [...draft.options],
    assertions: [...draft.assertions],
    answerText: draft.answerText,
    mediaFileNames: [],
    sourcePart: draft.sourcePart,
    sourceOrderInPart: -1,
    hasContentEdits: true,
    hasStemEdits: true,
  };
  return [q1, q2];
}
