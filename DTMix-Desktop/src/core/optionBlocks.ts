import { extractRawTopLevelBlocks } from "./layoutProfiles";
import {
  detectPart,
  inlineQuestionStarts,
  isEndMarker,
  isPartInstruction,
  isPrecededByDegreeOrUnit,
} from "./wordImportService";
import {
  detectedQuestionNumber,
  escapeXml,
  PPR_BLOCK_REGEX,
  splitParagraphAtSoftBreaks,
  unescapeXml,
  visibleText,
} from "./xmlUtils";

/**
 * Teachers set the options of a question in many ways: several on a line, labels in
 * table cells of their own, an option that runs over two paragraphs. Before a file is
 * read, each option is gathered in one paragraph that starts with its label and is
 * marked with it. The import and the export both start from this, so that they cannot
 * disagree on which text belongs to which label.
 */

/** Holds the label of the option a paragraph was gathered from; never written to a file. */
export const OPTION_ATTRIBUTE = "dtmixOption";
const OPTION_ATTRIBUTE_REGEX = / dtmixOption="[A-Da-d]"/g;

export function withoutOptionMarks(xml: string): string {
  return xml.replace(OPTION_ATTRIBUTE_REGEX, "");
}

/** The label of the option that this paragraph was gathered from, if it was. */
export function gatheredLabel(paragraph: string): string | null {
  return paragraph.match(/^<w:p dtmixOption="([A-Da-d])"/)?.[1] ?? null;
}

const CELL_REGEX = /<w:tc\b[\s\S]*?<\/w:tc>/g;
const START_MC_REGEX = /^\s*([A-D])\s*[:.]/;
const START_TF_REGEX = /^\s*([a-d])\s*[:).]/;
/** "13. Hiện tượng …": a question whose number stands without "Câu". */
const UNLABELLED_NUMBER_REGEX = /^\d{1,3}\s*[.):]\s*\p{Lu}/u;
/** Longer runs of paragraphs between two options are something else. */
const MAX_CONTINUATION = 4;

export function hasVisual(xml: string): boolean {
  return /<w:drawing\b|<m:oMath\b|<w:pict\b|<w:object\b/.test(xml);
}

export function startingLabel(xml: string, trueFalse: boolean): string | null {
  return visibleText(xml).match(trueFalse ? START_TF_REGEX : START_MC_REGEX)?.[1] ?? null;
}

export function extractParagraphsFromTable(tableXML: string): string[] {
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

function isBlank(xml: string): boolean {
  return visibleText(xml).trim() === "" && !hasVisual(xml);
}

/** The first paragraph with the content of the second at its end, on the same line. */
function joiningParagraphs(paragraph: string, extra: string): string {
  const end = paragraph.lastIndexOf("</w:p>");
  const extraEnd = extra.lastIndexOf("</w:p>");
  if (end === -1 || extraEnd === -1) return paragraph;
  const runs = extra
    .slice(extra.indexOf(">") + 1, extraEnd)
    .replace(PPR_BLOCK_REGEX, "")
    .replace(/<w:pPr\b[^>]*\/>/, "")
    .replace(/<w:tab\/>/g, '<w:t xml:space="preserve"> </w:t>');
  // The space between them goes into a run with text: runs of spaces alone get lost.
  const firstText = runs.match(/<w:t(?:\s[^>]*)?>(?=[^<]*\S)/);
  const spaced =
    firstText?.index !== undefined && !hasVisual(runs.slice(0, firstText.index))
      ? `${runs.slice(0, firstText.index)}<w:t xml:space="preserve"> ${runs.slice(firstText.index + firstText[0].length)}`
      : runs;
  return paragraph.slice(0, end) + spaced + paragraph.slice(end);
}

/**
 * The options of a table, one paragraph each in the order of the cells, or null
 * if the table holds anything else or cannot be taken apart safely.
 */
export function optionParagraphsFromTable(tableXML: string, trueFalse: boolean): string[] | null {
  if (tableXML.indexOf("<w:tbl>", 1) !== -1 || tableXML.indexOf("<w:tbl ", 1) !== -1) return null;
  if (tableXML.includes("<wp:anchor") || /position\s*:\s*absolute/i.test(tableXML)) return null;

  const options: string[] = [];
  const unlabelled: string[] = [];
  for (const cell of tableXML.match(CELL_REGEX) ?? []) {
    let isInOption = false;
    let loose = "";
    for (const paragraph of extractParagraphsFromTable(cell)) {
      if (isBlank(paragraph)) continue;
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

/** Stands for a picture or formula in the text of a paragraph. */
const OBJECT = "\uFFFC";

/** A piece of a paragraph that is kept whole, or a run of plain text that may be cut. */
interface Piece {
  text: string;
  isBold: boolean;
  render: (from: number, to: number) => string;
}

function runPieces(run: string): Piece[] {
  const open = run.match(/^<w:r\b[^>]*>/)?.[0] ?? "<w:r>";
  const children = extractRawTopLevelBlocks(run.slice(open.length, run.lastIndexOf("</w:r>")));
  const rPr = children[0]?.startsWith("<w:rPr") ? children[0] : "";
  const isBold = /<w:b(?:\s+w:val="(?:1|true|on)")?\s*\/>/.test(rPr);
  return children.slice(rPr ? 1 : 0).map((child) => {
    const content = child.match(/^<w:t(?:\s[^>]*)?>([\s\S]*)<\/w:t>$/);
    if (content) {
      const text = unescapeXml(content[1]);
      return {
        text,
        isBold,
        render: (from, to) =>
          `${open}${rPr}<w:t xml:space="preserve">${escapeXml(text.slice(from, to))}</w:t></w:r>`,
      };
    }
    const isBreak = /^<w:(?:br|cr)\b/.test(child) && !/w:type="(?:page|column)"/.test(child);
    const text = child.startsWith("<w:tab")
      ? "\t"
      : isBreak
        ? "\n"
        : /^<w:(?:drawing|pict|object|sym)\b|^<mc:AlternateContent\b/.test(child)
          ? OBJECT
          : "";
    // A line break inside an option would be read as the start of something new.
    const xml = isBreak ? '<w:t xml:space="preserve"> </w:t>' : child;
    return { text, isBold, render: () => `${open}${rPr}${xml}</w:r>` };
  });
}

/** The content of a paragraph as pieces that can be shared out among its options. */
function paragraphPieces(paragraph: string): Piece[] {
  const inner = paragraph
    .slice(paragraph.indexOf(">") + 1, paragraph.lastIndexOf("</w:p>"))
    .replace(PPR_BLOCK_REGEX, "")
    .replace(/<w:pPr\b[^>]*\/>/, "")
    .replace(/<w:smartTagPr\b[^>]*>[\s\S]*?<\/w:smartTagPr>|<\/?w:smartTag\b[^>]*>/g, "");
  return extractRawTopLevelBlocks(inner).flatMap((child): Piece[] => {
    if (/^<w:r[ >]/.test(child) && child.endsWith("</w:r>")) return runPieces(child);
    const text = /^<m:oMath/.test(child) ? OBJECT : /^<w:del\b/.test(child) ? "" : visibleText(child);
    return [{ text: text || (hasVisual(child) ? OBJECT : ""), isBold: false, render: () => child }];
  });
}

/** A paragraph, or one line of it, or a table, and the block of the file it comes from. */
interface Unit {
  xml: string;
  source: number;
  pieces: Piece[];
  text: string;
  /** Text or a picture that may carry on the option before it. */
  isLoose: boolean;
  isBlank: boolean;
  /** It starts with the label of an option. */
  startsOption: boolean;
  trueFalse: boolean;
}

interface LabelPosition {
  label: string;
  unit: number;
  offset: number;
  score: number;
}

/** Everything in a unit that looks like the label of an option, and how much it does. */
function labelCandidates(unit: Unit, index: number): LabelPosition[] {
  const { text, trueFalse } = unit;
  const regex = trueFalse
    ? /(?<![\p{L}\p{N}°º℃℉])([a-d])\s{0,2}[).:]/gu
    : /(?<![\p{L}\p{N}°º℃℉])([A-D])\s{0,2}[.:]/gu;
  const found: LabelPosition[] = [];
  for (const match of text.matchAll(regex)) {
    const offset = match.index ?? 0;
    const before = text.slice(0, offset);
    const space = before.match(/\s*$/)?.[0] ?? "";
    const previous = before.trimEnd().slice(-1);
    let score = 1;
    if (previous === "") score = 4;
    else if (/[\t\n]|\s\s/.test(space)) score = 3;
    // "A. 5 B. 6 C. 7 D. 8" or "A. 5 C. B. 6 C.": a label only for want of a better one.
    else if (isPrecededByDegreeOrUnit(text, offset)) score = 0.5;
    else if (space !== "") score = 1.5;
    // "Φ = B.S.cosα" and "(A. Einstein)" are not options.
    if (/[=+\-−*/×·<>≤≥≈(]/.test(previous)) score -= 2;
    const after = text.slice(offset + match[0].length);
    if (/^[\p{L}\p{N}]/u.test(after)) score -= 0.5;
    if (/^\s*$/.test(after) === false && isBoldAt(unit, offset)) score += 1;
    if (score > 0) found.push({ label: match[1], unit: index, offset, score });
  }
  return found;
}

function isBoldAt(unit: Unit, offset: number): boolean {
  let start = 0;
  for (const piece of unit.pieces) {
    if (offset < start + piece.text.length) return piece.isBold;
    start += piece.text.length;
  }
  return false;
}

/** The best "A, B, C, D" in this order that begins with `first`, or null. */
function labelSequence(first: LabelPosition, candidates: LabelPosition[]): LabelPosition[] | null {
  const isAfter = (a: LabelPosition, b: LabelPosition) =>
    a.unit > b.unit || (a.unit === b.unit && a.offset > b.offset);
  let paths: Array<{ path: LabelPosition[]; score: number }> = [{ path: [first], score: 0 }];
  for (const step of [1, 2, 3]) {
    const label = String.fromCharCode(first.label.charCodeAt(0) + step);
    const longer: typeof paths = [];
    for (const candidate of candidates) {
      if (candidate.label !== label) continue;
      let best: (typeof paths)[number] | null = null;
      for (const p of paths) {
        if (isAfter(candidate, p.path[p.path.length - 1]) && (!best || p.score > best.score)) best = p;
      }
      if (best) longer.push({ path: [...best.path, candidate], score: best.score + candidate.score });
    }
    paths = longer;
  }
  if (paths.length === 0) return null;
  return paths.reduce((best, p) => (p.score > best.score ? p : best)).path;
}

/** The options may start on the line of the question: "… là đúng? A. Điện áp …" */
function followsQuestion(opening: Unit, first: LabelPosition): boolean {
  if (first.score < 1.5) return false;
  const question = opening.text.slice(0, first.offset);
  const start = question.trim();
  if (detectedQuestionNumber(start) !== null || UNLABELLED_NUMBER_REGEX.test(start)) return true;
  return first.score >= 3 || /[?:.;…)]\s*$/.test(question);
}

/**
 * The labels of one question: as few paragraphs as hold them all, unless the next
 * paragraph starts with one of them too.
 */
function shortestSequence(
  first: LabelPosition,
  candidates: LabelPosition[],
  units: Unit[],
  end: number
): LabelPosition[] | null {
  for (let last = first.unit; last < end; last++) {
    if (units[last].isBlank) continue;
    const path = labelSequence(first, candidates.filter((c) => c.unit <= last));
    if (!path) continue;
    const next = units.slice(last + 1, end).find((unit) => !unit.isBlank);
    if (!next?.startsOption) return path;
  }
  return null;
}

/** What the units hold between two places, as the content of one paragraph. */
function contentBetween(units: Unit[], from: [number, number], to: [number, number]): string {
  let xml = "";
  for (let index = from[0]; index <= to[0] && index < units.length; index++) {
    const unit = units[index];
    const start = index === from[0] ? from[1] : 0;
    const limit = index === to[0] ? to[1] : unit.text.length;
    const end = start + unit.text.slice(start, limit).trimEnd().length;
    if (index > from[0] && end > start) xml += '<w:r><w:t xml:space="preserve"> </w:t></w:r>';
    let position = 0;
    for (const piece of unit.pieces) {
      const pieceEnd = position + piece.text.length;
      const isInside =
        piece.text === "" ? position >= start && position < end : pieceEnd > start && position < end;
      if (isInside) xml += piece.render(Math.max(0, start - position), Math.min(piece.text.length, end - position));
      position = pieceEnd;
    }
  }
  return xml;
}

function optionParagraph(label: string, pPr: string, content: string): string {
  return `<w:p ${OPTION_ATTRIBUTE}="${label}">${pPr}${content}</w:p>`;
}

const pPrOf = (paragraph: string) =>
  (paragraph.match(PPR_BLOCK_REGEX)?.[0] ?? "").replace(/<w:numPr\b[\s\S]*?<\/w:numPr>/g, "");

/** The four options that start in a unit, each in a paragraph of its own. */
function gatheredFrom(units: Unit[], index: number): { stem: string; options: string[]; next: number } | null {
  const opening = units[index];
  let end = index + 1;
  while (end < units.length && units[end].trueFalse === opening.trueFalse) {
    const unit = units[end];
    if (!unit.isBlank && !unit.isLoose && !(unit.startsOption && !/^\s*a/i.test(unit.text))) break;
    end += 1;
  }
  const candidates = units.slice(index, end).flatMap((unit, i) => labelCandidates(unit, index + i));
  const firsts = candidates.filter((c) => c.unit === index && c.label.toLowerCase() === "a");
  const first = opening.startsOption ? firsts[0] : firsts.reverse().find((c) => followsQuestion(opening, c));
  if (!first) return null;
  const path = shortestSequence(first, candidates, units, end);
  if (!path) return null;
  // Beside the question itself, only labels that stand apart are options.
  if (!opening.startsOption && path.some((position) => position.score < 1.5)) return null;

  // Paragraphs that carry on an option, for each but the last.
  const used = (from: number, to: number) => units.slice(from, to).filter((u) => !u.isBlank).length;
  const counts = path.slice(0, -1).map((position, i) => {
    const next = path[i + 1];
    const startsUnit = units[next.unit].text.slice(0, next.offset).trim() === "";
    return used(position.unit + 1, startsUnit ? next.unit : next.unit + 1);
  });
  if (counts.some((count) => count > MAX_CONTINUATION)) return null;

  // Nothing marks the end of the last option: it goes on for as long as the others
  // did, unless that would leave the next question without its text.
  const last = path[path.length - 1];
  const loose: number[] = [];
  for (let i = last.unit + 1; i < end && loose.length <= MAX_CONTINUATION; i++) if (!units[i].isBlank) loose.push(i);
  const following = units.slice(end).find((u) => !u.isBlank);
  const isNextUnnumbered = following?.startsOption === true;
  let taken = 0;
  const usual = counts.every((count) => count === counts[0]) ? counts[0] : 0;
  if (usual > 0 && (isNextUnnumbered ? loose.length > usual : loose.length >= usual)) taken = usual;
  while (taken < loose.length && units[loose[taken]].source === units[last.unit].source) taken += 1;
  const lastUnit = taken > 0 ? loose[taken - 1] : last.unit;

  const places = path.map((position): [number, number] => [position.unit, position.offset]);
  places.push([lastUnit, units[lastUnit].text.length]);
  const options = path.map((position, i) =>
    optionParagraph(position.label, pPrOf(units[position.unit].xml), contentBetween(units, places[i], places[i + 1]))
  );
  const stem = opening.startsOption
    ? ""
    : `${opening.xml.match(/^<w:p\b[^>]*>/)?.[0] ?? "<w:p>"}${opening.xml.match(PPR_BLOCK_REGEX)?.[0] ?? ""}${contentBetween(units, [index, 0], places[0])}</w:p>`;
  return { stem, options, next: lastUnit + 1 };
}

/** Questions run together in one paragraph are told apart by the import. */
function holdsSeveralQuestions(text: string): boolean {
  if (inlineQuestionStarts(text.trim()).length > 0) return true;
  const laterLines = text.trim().split("\n").slice(1).map((line) => line.trim());
  return laterLines.some(
    (line) =>
      detectedQuestionNumber(line) !== null || UNLABELLED_NUMBER_REGEX.test(line) || detectPart(line) !== null
  );
}

function unitsOf(blocks: string[]): Unit[] {
  const units: Unit[] = [];
  let part = "";
  let isEssay = false;

  const paragraphUnit = (xml: string, source: number): Unit => {
    const trueFalse = part === "Phần II";
    const isParagraph = /^<w:p[ >]/.test(xml) && xml.endsWith("</w:p>");
    let pieces = isParagraph && !isEssay ? paragraphPieces(xml) : [];
    let text = pieces.map((piece) => piece.text).join("");
    if (holdsSeveralQuestions(text)) {
      pieces = [];
      text = "";
    }
    const startsOption = (trueFalse ? START_TF_REGEX : START_MC_REGEX).test(text);
    const plain = visibleText(xml).trim();
    const isLoose =
      isParagraph &&
      !isEssay &&
      !startsOption &&
      !/<w:numPr\b|<w:sectPr\b|w:type="page"/.test(xml) &&
      detectedQuestionNumber(plain) === null &&
      !UNLABELLED_NUMBER_REGEX.test(plain) &&
      !isEndMarker(plain) &&
      !isPartInstruction(plain, true);
    return { xml, source, pieces, text, isLoose, isBlank: isBlank(xml), startsOption, trueFalse };
  };

  blocks.forEach((block, source) => {
    if (!block.startsWith("<w:tbl")) {
      for (const xml of splitParagraphAtSoftBreaks(block)) {
        const detected = detectPart(visibleText(xml).trim());
        if (detected) {
          part = detected.name;
          isEssay = detected.isEssay || part === "Phần IV";
        }
        const unit = paragraphUnit(xml, source);
        units.push(detected ? { ...unit, pieces: [], text: "", isLoose: false, startsOption: false } : unit);
      }
      return;
    }
    const whole = { xml: block, source, pieces: [], text: "", isLoose: false, isBlank: false, startsOption: false };
    const trueFalse = part === "Phần II";
    const options = isEssay ? null : optionParagraphsFromTable(block, trueFalse);
    const inOrder = (options ?? [])
      .map((option) => ({ option, label: startingLabel(option, trueFalse) ?? "" }))
      .sort((a, b) => a.label.localeCompare(b.label));
    const labels = inOrder.map((o) => o.label).join("").toUpperCase();
    // Two options may share a cell; a table with anything else in it stays one.
    const isWhole = !labels.startsWith("A") || new Set(labels).size !== labels.length;
    if (isWhole) units.push({ ...whole, trueFalse });
    else for (const { option } of inOrder) units.push(paragraphUnit(option, source));
  });
  return units;
}

function gatheringOptionsInBody(bodyXML: string): string {
  const blocks = extractRawTopLevelBlocks(bodyXML);
  const units = unitsOf(blocks);
  const isOptionTable = (source: number) => blocks[source].startsWith("<w:tbl");

  const output: Array<{ xml: string; source: number }> = [];
  const changed = new Set<number>();
  let index = 0;
  while (index < units.length) {
    const unit = units[index];
    const isOpening = unit.startsOption ? /^\s*a/i.test(unit.text) : /a\s{0,2}[.:)]/i.test(unit.text);
    const gathered = isOpening ? gatheredFrom(units, index) : null;
    // A table is taken apart as a whole or not at all.
    const cutsTable =
      gathered !== null &&
      gathered.next < units.length &&
      units[gathered.next].source === units[gathered.next - 1].source &&
      isOptionTable(units[gathered.next].source);
    if (!gathered || cutsTable) {
      output.push(unit);
      index += 1;
      continue;
    }
    for (const xml of [...(gathered.stem ? [gathered.stem] : []), ...gathered.options]) {
      output.push({ xml, source: unit.source });
    }
    for (let i = index; i < gathered.next; i++) changed.add(units[i].source);
    index = gathered.next;
  }

  let last = -1;
  let result = "";
  for (const { xml, source } of output) {
    if (changed.has(source)) result += xml;
    else if (source !== last) result += blocks[source];
    last = source;
  }
  return result;
}

/** The document with each option of its questions in one marked paragraph of its own. */
export function gatheringOptions(documentXML: string): string {
  const bodyTag = "<w:body>";
  const start = documentXML.indexOf(bodyTag);
  const bodyEnd = documentXML.lastIndexOf("</w:body>");
  if (start === -1 || bodyEnd === -1) return documentXML;
  const from = start + bodyTag.length;
  return documentXML.slice(0, from) + gatheringOptionsInBody(documentXML.slice(from, bodyEnd)) + documentXML.slice(bodyEnd);
}
