import { extractRawTopLevelBlocks, intAttribute } from "./layoutProfiles";
import type { DocxLayoutProfile } from "./types";
import {
  flattenGraphics,
  flattenMath,
  inlinePieces,
  isOn,
  TEXT_DOWN_EM,
  TEXT_UP_EM,
} from "./textMetrics";

/**
 * Counts the pages Word will lay an exam out on, by breaking its text into
 * lines and its lines into pages. estimateA4PageCount deliberately errs on the
 * high side to pick a font size that fits; this one decides whether the count
 * is odd or even, so it must not lean either way.
 */

/** How far Word narrows the spaces of a justified line to fit one more word in. */
const JUSTIFIED_SPACE_SHRINK = 0.2;

/** The paragraph settings that decide line height and spacing; absent ones come from styles. */
interface ParagraphLook {
  before?: number;
  after?: number;
  line?: number;
  lineRule?: string;
  justified?: boolean;
  size?: number;
}

function paragraphLook(xml: string): ParagraphLook {
  const look: ParagraphLook = {};
  const spacing = xml.match(/<w:spacing\b[^>]*w:(?:before|after|line)=[^>]*>/)?.[0] ?? "";
  for (const name of ["before", "after", "line"] as const) {
    const value = spacing ? intAttribute(`w:${name}`, spacing) : null;
    if (value !== null) look[name] = value;
  }
  if (look.line !== undefined) look.lineRule = spacing.match(/w:lineRule="(\w+)"/)?.[1] ?? "auto";
  const jc = xml.match(/<w:jc\b[^>]*w:val="(\w+)"/)?.[1];
  if (jc) look.justified = jc === "both";
  const size = intAttribute("w:val", xml.match(/<w:sz\s[^>]*>/)?.[0] ?? "");
  if (size) look.size = size / 2;
  return look;
}

/** Resolves what a paragraph inherits from the document's styles. */
class StyleSheet {
  private readonly styles = new Map<string, string>();
  private readonly documentDefaults: ParagraphLook;
  private readonly defaultParagraphStyle: string | null = null;

  constructor(stylesXML: string) {
    this.documentDefaults = paragraphLook(
      stylesXML.match(/<w:docDefaults>[\s\S]*?<\/w:docDefaults>/)?.[0] ?? ""
    );
    for (const m of stylesXML.matchAll(/<w:style\b([^>]*)>[\s\S]*?<\/w:style>/g)) {
      const id = m[1].match(/w:styleId="([^"]+)"/)?.[1];
      if (!id) continue;
      this.styles.set(id, m[0]);
      if (/w:type="paragraph"/.test(m[1]) && /w:default="1"/.test(m[1])) this.defaultParagraphStyle = id;
    }
  }

  private look(id: string | null, depth = 0): ParagraphLook {
    const style = id ? this.styles.get(id) : undefined;
    if (!style || depth > 10) return {};
    const parent = style.match(/<w:basedOn\s+w:val="([^"]+)"/)?.[1] ?? null;
    return { ...this.look(parent, depth + 1), ...paragraphLook(style) };
  }

  /** Size of text in a paragraph with no settings of its own. */
  get textSize(): number | null {
    return this.paragraph("", null).size ?? null;
  }

  paragraph(pPr: string, tableStyle: string | null): ParagraphLook {
    // Run settings here are those of the paragraph mark, not of the text.
    const { size: _markSize, ...own } = paragraphLook(pPr);
    const id = pPr.match(/<w:pStyle\s+w:val="([^"]+)"/)?.[1] ?? this.defaultParagraphStyle;
    return {
      ...this.documentDefaults,
      ...this.look(tableStyle),
      ...this.look(id),
      ...own,
    };
  }
}

export function defaultTextSize(stylesXML: string): number | null {
  return new StyleSheet(stylesXML).textSize;
}

interface LayoutContext {
  styles: StyleSheet;
  fontSizePt: number;
  tableStyle: string | null;
}

/** A paragraph or table row, as the page breaker sees it. Heights are in points. */
interface FlowItem {
  before: number;
  after: number;
  lines: number[];
  keepNext: boolean;
  keepLines: boolean;
  breakBefore: boolean;
  breakAfter: boolean;
}

function innerXML(block: string): string {
  return block.slice(block.indexOf(">") + 1, block.lastIndexOf("</"));
}

function paragraphItem(xml: string, widthPt: number, context: LayoutContext): FlowItem {
  const pPr = xml.match(/<w:pPr>[\s\S]*?<\/w:pPr>/)?.[0] ?? "";
  const content = flattenMath(pPr ? xml.replace(pPr, "") : xml);
  const look = context.styles.paragraph(pPr, context.tableStyle);
  const indent = pPr.match(/<w:ind\b[^>]*\/>/)?.[0] ?? "";
  const points = (name: string, tag: string) => (tag ? (intAttribute(name, tag) ?? 0) / 20 : 0);

  const left = points("w:left", indent);
  const firstLine = points("w:firstLine", indent) - points("w:hanging", indent);
  const right = widthPt - points("w:right", indent);
  const stops = Array.from(pPr.matchAll(/<w:tab\s[^>]*\/>/g), (m) => m[0])
    .filter((tag) => !/w:val="(?:clear|bar)"/.test(tag))
    .map((tag) => ({ at: points("w:pos", tag), isLeft: /w:val="(?:left|start|num)"/.test(tag) }));

  const lineRule = look.lineRule ?? "auto";
  const lineValue = look.line ?? 240;
  const defaultSize = look.size ?? context.fontSizePt;
  const markSize = paragraphLook(pPr).size ?? defaultSize;
  const emptyLine = { size: 0, up: 0, down: 0, graphic: 0 };
  const lineHeight = ({ size, up, down, graphic }: typeof emptyLine): number => {
    if (lineRule === "exact") return lineValue / 20;
    const textSize = size || markSize;
    const text = Math.max(up, textSize * TEXT_UP_EM) + Math.max(down, textSize * TEXT_DOWN_EM);
    const natural = Math.max(text, graphic > 0 ? graphic + textSize * 0.22 : 0);
    if (lineRule === "atLeast") return Math.max(natural, lineValue / 20);
    return natural + text * (lineValue / 240 - 1);
  };

  const lines: number[] = [];
  let blockHeight = 0;
  let breakAfter = false;

  let x = left + firstLine;
  let spaces = 0;
  let line = { ...emptyLine };
  let word = { ...emptyLine, width: 0 };
  const endLine = () => {
    lines.push(lineHeight(line));
    x = left;
    spaces = 0;
    line = { ...emptyLine };
  };
  // Moves the pending word to the line, or to a new one when it does not fit.
  const endWord = () => {
    const slack = look.justified ? spaces * JUSTIFIED_SPACE_SHRINK : 0;
    if (word.width > 0 && x + word.width > right + slack + 0.01 && x > left) endLine();
    x += word.width;
    line = {
      size: Math.max(line.size, word.size),
      up: Math.max(line.up, word.up),
      down: Math.max(line.down, word.down),
      graphic: Math.max(line.graphic, word.graphic),
    };
    word = { ...emptyLine, width: 0 };
  };

  for (const piece of inlinePieces(content, defaultSize)) {
    if (piece.kind === "text") {
      if (piece.char === " ") {
        endWord();
        x += piece.width;
        spaces += piece.width;
        line.size = Math.max(line.size, piece.size);
      } else {
        word.width += piece.width;
        word.size = Math.max(word.size, piece.size);
        if (piece.char === "-" || piece.char === "–") endWord();
      }
    } else if (piece.kind === "math") {
      if (word.up > 0) endWord();
      word.width += piece.width;
      word.size = Math.max(word.size, piece.size);
      word.up = Math.max(word.up, piece.up);
      word.down = Math.max(word.down, piece.down);
    } else if (piece.kind === "tab") {
      endWord();
      const stop = stops.find((s) => s.at > x + 0.01);
      if (!stop || stop.isLeft) {
        const next = stop ? stop.at : (Math.floor(x / 36 + 0.001) + 1) * 36;
        if (next > right) endLine();
        else x = next;
      }
    } else if (piece.kind === "break") {
      endWord();
      if (piece.isPageBreak) breakAfter = true;
      else endLine();
    } else if (piece.wrap === "block") {
      blockHeight += piece.height;
    } else if (piece.wrap === "inline") {
      endWord();
      word.width = piece.width;
      word.graphic = piece.height;
      endWord();
    }
  }
  endWord();
  endLine();

  if (blockHeight > 0) lines.unshift(blockHeight);
  return {
    before: (look.before ?? 0) / 20,
    after: (look.after ?? 0) / 20,
    lines,
    keepNext: isOn("keepNext", pPr),
    keepLines: isOn("keepLines", pPr),
    breakBefore: isOn("pageBreakBefore", pPr),
    breakAfter,
  };
}

/** One side of a cell's margins in points: its own, else the table's, else Word's default. */
function cellMargin(side: "top" | "bottom" | "left" | "right", cell: string, table: string): number {
  const own = cell.match(/<w:tcMar>[\s\S]*?<\/w:tcMar>/)?.[0] ?? "";
  const shared = table.match(/<w:tblCellMar>[\s\S]*?<\/w:tblCellMar>/)?.[0] ?? "";
  for (const margins of [own, shared]) {
    const tag = margins.match(new RegExp(`<w:${side}\\b[^>]*>`))?.[0];
    if (tag) return (intAttribute("w:w", tag) ?? 0) / 20;
  }
  return side === "left" || side === "right" ? 5.4 : 0;
}

function tableItems(xml: string, widthPt: number, outer: LayoutContext): FlowItem[] {
  const parts = extractRawTopLevelBlocks(innerXML(xml));
  const tblPr = parts.find((p) => p.startsWith("<w:tblPr>")) ?? "";
  const context = { ...outer, tableStyle: tblPr.match(/<w:tblStyle\s+w:val="([^"]+)"/)?.[1] ?? null };
  const grid = Array.from(
    (parts.find((p) => p.startsWith("<w:tblGrid")) ?? "").matchAll(/<w:gridCol\b[^>]*>/g),
    (m) => (intAttribute("w:w", m[0]) ?? 0) / 20
  );
  return parts
    .filter((p) => /^<w:tr[ >]/.test(p))
    .map((row) => {
      const cells = extractRawTopLevelBlocks(innerXML(row)).filter((c) => /^<w:tc[ >]/.test(c));
      const rowHeight = row.match(/<w:trHeight\b[^>]*>/)?.[0] ?? "";
      const minimum = rowHeight ? (intAttribute("w:val", rowHeight) ?? 0) / 20 : 0;
      let column = 0;
      let tallest: number[] = [];
      let height = 0;
      let keepNext = false;
      cells.forEach((cell, index) => {
        const span = intAttribute("w:val", cell.match(/<w:gridSpan\b[^>]*>/)?.[0] ?? "") ?? 1;
        const gridWidth = grid.slice(column, column + span).reduce((sum, w) => sum + w, 0);
        column += span;
        const cellWidth = gridWidth || widthPt / cells.length;
        const margin = (side: "top" | "bottom" | "left" | "right") => cellMargin(side, cell, tblPr);
        const items = flowItems(innerXML(cell), cellWidth - margin("left") - margin("right"), context);
        const lines: number[] = [];
        items.forEach((item, i) => {
          const gap = i === 0 ? margin("top") + item.before : Math.max(items[i - 1].after, item.before);
          const itemLines = [...item.lines];
          itemLines[0] += gap;
          lines.push(...itemLines);
        });
        if (items.length > 0) lines[lines.length - 1] += items[items.length - 1].after + margin("bottom");
        const cellHeight = lines.reduce((sum, h) => sum + h, 0);
        if (cellHeight > height) {
          height = cellHeight;
          tallest = lines;
        }
        if (index === 0) keepNext = items[0]?.keepNext ?? false;
      });
      const isExact = rowHeight.includes('w:hRule="exact"');
      const fixed = isExact || height < minimum;
      return {
        before: 0,
        after: 0,
        lines: fixed ? [minimum + 0.5] : [...tallest.slice(0, -1), (tallest[tallest.length - 1] ?? 0) + 0.5],
        keepNext,
        keepLines: isOn("cantSplit", row),
        breakBefore: false,
        breakAfter: false,
      };
    });
}

function flowItems(xml: string, widthPt: number, context: LayoutContext): FlowItem[] {
  // A picture with text around it narrows the paragraphs beside it.
  let besideHeight = 0;
  let besideWidth = 0;
  return extractRawTopLevelBlocks(xml).flatMap((block) => {
    if (block.startsWith("<w:tbl>") || block.startsWith("<w:tbl ")) {
      return tableItems(block, widthPt, context);
    }
    if (!/^<w:p[ />]/.test(block)) return [];
    for (const m of block.matchAll(/<graphic w="([\d.]+)" h="([\d.]+)" wrap="square"\/>/g)) {
      besideWidth = Math.max(besideHeight > 0 ? besideWidth : 0, parseFloat(m[1]) + 9);
      besideHeight = Math.max(besideHeight, parseFloat(m[2]));
    }
    const isBeside = besideHeight > 0 && widthPt - besideWidth > 72;
    const item = paragraphItem(block, isBeside ? widthPt - besideWidth : widthPt, context);
    besideHeight -= item.lines.reduce((sum, h) => sum + h, Math.max(item.before, item.after));
    return [item];
  });
}

/** `headroom` is the share of each page to leave empty, to see whether a count is a close call. */
export function countExamPages(
  xml: string,
  sectionXML: string,
  profile: DocxLayoutProfile,
  stylesXML = "",
  headroom = 0
): number {
  const pgSz = sectionXML.match(/<w:pgSz\b[^>]*\/>/)?.[0] ?? "";
  const pgMar = sectionXML.match(/<w:pgMar\b[^>]*\/>/)?.[0] ?? "";
  const twips = (name: string, tag: string, fallback: number) =>
    (tag ? intAttribute(name, tag) : null) ?? fallback;
  const cols = sectionXML.match(/<w:cols\b[^>]*>/)?.[0] ?? "";
  const columns = Math.max(1, twips("w:num", cols, 1));
  const textWidth =
    twips("w:w", pgSz, 11906) -
    twips("w:left", pgMar, profile.marginLeftTwips) -
    twips("w:right", pgMar, profile.marginRightTwips) -
    twips("w:gutter", pgMar, 0);
  // A footer that does not fit in the margin takes its room from the text.
  const footerTop =
    twips("w:footer", pgMar, profile.footerTwips) + 20 * profile.fontSizePt * (TEXT_UP_EM + TEXT_DOWN_EM);
  const bottom = Math.max(twips("w:bottom", pgMar, profile.marginBottomTwips), footerTop);
  const pageHeight =
    ((1 - headroom) *
      (twips("w:h", pgSz, 16838) - twips("w:top", pgMar, profile.marginTopTwips) - bottom)) /
    20;

  const width = (textWidth - (columns - 1) * twips("w:space", cols, 720)) / columns;

  const items = flowItems(flattenGraphics(xml), width / 20, {
    styles: new StyleSheet(stylesXML),
    fontSizePt: profile.fontSizePt,
    tableStyle: null,
  });
  const total = (lines: number[]) => lines.reduce((sum, h) => sum + h, 0);
  // Lines that must share a page with the first one (widow/orphan control).
  const opening = (item: FlowItem) =>
    item.keepLines || item.lines.length <= 3 ? total(item.lines) : item.lines[0] + item.lines[1];

  // With several columns to a page, each of them is filled like a page.
  let filled = 1;
  let y = 0;
  let previousAfter = 0;
  let pendingBreak = false;
  const newPage = () => {
    filled += 1;
    y = 0;
    previousAfter = 0;
  };

  items.forEach((item, index) => {
    if (pendingBreak || (item.breakBefore && y > 0)) {
      filled = Math.ceil(filled / columns) * columns;
      newPage();
    }
    pendingBreak = item.breakAfter;

    const gap = (it: FlowItem, after: number) => Math.max(after, it.before);
    if (y > 0) {
      let needed = gap(item, previousAfter);
      let k = index;
      while (items[k].keepNext && k + 1 < items.length) {
        needed += total(items[k].lines) + gap(items[k + 1], items[k].after);
        k += 1;
      }
      needed += opening(items[k]);
      if (y + needed > pageHeight && needed <= pageHeight) newPage();
    }

    // Word drops the space before a paragraph that opens a new page.
    if (y > 0 || filled === 1) y += gap(item, previousAfter);
    let remaining = item.lines;
    while (remaining.length > 0) {
      let fitting = 0;
      let height = 0;
      while (fitting < remaining.length && y + height + remaining[fitting] <= pageHeight + 0.01) {
        height += remaining[fitting];
        fitting += 1;
      }
      if (fitting < remaining.length) {
        if (fitting === remaining.length - 1 && fitting > 2) fitting -= 1;
        if (fitting === 0 && y === 0) fitting = 1;
        y += total(remaining.slice(0, fitting));
        remaining = remaining.slice(fitting);
        newPage();
      } else {
        y += height;
        remaining = [];
      }
    }
    previousAfter = item.after;
  });
  return Math.ceil(filled / columns);
}
