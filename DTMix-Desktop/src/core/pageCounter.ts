import { extractRawTopLevelBlocks, intAttribute } from "./layoutProfiles";
import type { DocxLayoutProfile } from "./types";
import { unescapeXml } from "./xmlUtils";

/**
 * Counts the pages Word will lay an exam out on, by breaking its text into
 * lines and its lines into pages. estimateA4PageCount deliberately errs on the
 * high side to pick a font size that fits; this one decides whether the count
 * is odd or even, so it must not lean either way.
 */

// Advance widths of Times New Roman, in 1/1000 em, for U+0020..U+007E.
const REGULAR_WIDTHS = [
  250, 333, 408, 500, 500, 833, 778, 180, 333, 333, 500, 564, 250, 333, 250, 278, 500, 500, 500, 500,
  500, 500, 500, 500, 500, 500, 278, 278, 564, 564, 564, 444, 921, 722, 667, 667, 722, 611, 556, 722,
  722, 333, 389, 722, 611, 889, 722, 722, 556, 722, 667, 556, 611, 722, 722, 944, 722, 722, 611, 333,
  278, 333, 469, 500, 333, 444, 500, 444, 500, 444, 333, 500, 500, 278, 278, 500, 278, 778, 500, 500,
  500, 500, 333, 389, 278, 500, 500, 722, 500, 500, 444, 480, 200, 480, 541,
];
const BOLD_WIDTHS = [
  250, 333, 555, 500, 500, 1000, 833, 278, 333, 333, 500, 570, 250, 333, 250, 278, 500, 500, 500, 500,
  500, 500, 500, 500, 500, 500, 333, 333, 570, 570, 570, 500, 930, 722, 667, 722, 722, 667, 611, 778,
  778, 389, 500, 778, 667, 944, 722, 778, 611, 778, 722, 556, 667, 722, 722, 1000, 722, 722, 667, 333,
  278, 333, 581, 500, 333, 500, 556, 444, 556, 444, 333, 500, 556, 278, 333, 556, 278, 833, 556, 500,
  556, 556, 444, 389, 333, 556, 500, 722, 500, 500, 444, 394, 220, 394, 520,
];
/** Letters that are not a plain letter plus an accent, and common symbols: [regular, bold]. */
const OTHER_WIDTHS: Record<string, [number, number]> = {
  "đ": [500, 556], "Đ": [722, 722], "ơ": [529, 554], "Ơ": [722, 778], "ư": [542, 600], "Ư": [776, 796],
  "…": [1000, 1000], "°": [400, 400], "·": [333, 333], "–": [500, 500],
  "’": [333, 333], "‘": [333, 333], "“": [444, 500], "”": [444, 500],
};
/** Line height of Times New Roman at single spacing, in em. */
const LINE_EM = 1.15;
/** How far Word narrows the spaces of a justified line to fit one more word in. */
const JUSTIFIED_SPACE_SHRINK = 0.2;

function charWidthEm(char: string, bold: boolean): number {
  const marks = char.normalize("NFD");
  // Tone marks add no width, but the horn of ơ and ư does.
  const base = marks.includes("\u031b") ? (marks[0] + "\u031b").normalize("NFC") : marks[0];
  const other = OTHER_WIDTHS[base];
  if (other) return other[bold ? 1 : 0] / 1000;
  return ((bold ? BOLD_WIDTHS : REGULAR_WIDTHS)[base.charCodeAt(0) - 32] ?? 550) / 1000;
}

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

  paragraph(pPr: string, tableStyle: string | null): ParagraphLook {
    const id = pPr.match(/<w:pStyle\s+w:val="([^"]+)"/)?.[1] ?? this.defaultParagraphStyle;
    return {
      ...this.documentDefaults,
      ...this.look(tableStyle),
      ...this.look(id),
      ...paragraphLook(pPr),
    };
  }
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

const GRAPHIC_REGEX =
  /<w:drawing\b[\s\S]*?<\/w:drawing>|<w:pict\b[\s\S]*?<\/w:pict>|<w:object\b[\s\S]*?<\/w:object>/g;
const INLINE_TOKEN_REGEX =
  /<w:rPr>[\s\S]*?<\/w:rPr>|<w:r[ >]|<w:t(?:\s[^>]*)?>([^<]*)<\/w:t>|<m:t(?:\s[^>]*)?>([^<]*)<\/m:t>|<w:tab\/>|<w:br\b[^>]*>|<m:f>|<graphic\b[^>]*>/g;

/** Replaces each picture or equation object by one empty tag with its size. */
function flattenGraphics(xml: string): string {
  return xml
    .replace(/<mc:Fallback\b[\s\S]*?<\/mc:Fallback>/g, "")
    .replace(/<w:sdtPr\b[\s\S]*?<\/w:sdtPr>|<w:sdtEndPr\b[\s\S]*?<\/w:sdtEndPr>|<\/?w:sdt(?:Content)?>/g, "")
    .replace(GRAPHIC_REGEX, (graphic) => {
      const extent = graphic.match(/<wp:extent\b[^>]*>/)?.[0];
      let width = 0;
      let height = 0;
      if (extent) {
        width = (intAttribute("cx", extent) ?? 0) / 12700;
        height = (intAttribute("cy", extent) ?? 0) / 12700;
      } else {
        width = parseFloat(graphic.match(/[";\s]width\s*:\s*([\d.]+)\s*pt/i)?.[1] ?? "0");
        height = parseFloat(graphic.match(/[";\s]height\s*:\s*([\d.]+)\s*pt/i)?.[1] ?? "0");
      }
      const floats = graphic.includes("<wp:anchor") || /position\s*:\s*absolute/i.test(graphic);
      // Text runs over or behind a picture that has no wrapping.
      if (floats && (graphic.includes("<wp:wrapNone") || !extent)) return "";
      const wrap = !floats ? "inline" : graphic.includes("<wp:wrapTopAndBottom") ? "block" : "square";
      return `<graphic w="${width}" h="${height}" wrap="${wrap}"/>`;
    });
}

function innerXML(block: string): string {
  return block.slice(block.indexOf(">") + 1, block.lastIndexOf("</"));
}

function isOn(tag: string, xml: string): boolean {
  const m = xml.match(new RegExp(`<w:${tag}(?:\\s[^>]*)?/>`));
  return m !== null && !/w:val="(?:0|false|off)"/.test(m[0]);
}

function paragraphItem(xml: string, widthPt: number, context: LayoutContext): FlowItem {
  const pPr = xml.match(/<w:pPr>[\s\S]*?<\/w:pPr>/)?.[0] ?? "";
  const content = pPr ? xml.replace(pPr, "") : xml;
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
  const lineHeight = (textSize: number, extra: number, graphic: number): number => {
    const text = textSize * LINE_EM;
    if (lineRule === "exact") return lineValue / 20;
    const natural = Math.max(text + extra, graphic > 0 ? graphic + textSize * 0.22 : 0);
    if (lineRule === "atLeast") return Math.max(natural, lineValue / 20);
    return natural + (text + extra) * (lineValue / 240 - 1);
  };

  const sizeOf = (rPr: string) => (intAttribute("w:val", rPr.match(/<w:sz\s[^>]*>/)?.[0] ?? "") ?? 0) / 2;
  const defaultSize = look.size ?? context.fontSizePt;
  const lines: number[] = [];
  let blockHeight = 0;
  let breakAfter = false;
  let size = defaultSize;
  let bold = false;

  let x = left + firstLine;
  let word = 0;
  let spaces = 0;
  let lineSize = 0;
  let lineExtra = 0;
  let lineGraphic = 0;
  const endLine = () => {
    lines.push(lineHeight(lineSize || defaultSize, lineExtra, lineGraphic));
    x = left;
    spaces = 0;
    lineSize = 0;
    lineExtra = 0;
    lineGraphic = 0;
  };
  // Moves the pending word to the line, or to a new one when it does not fit.
  const endWord = () => {
    const slack = look.justified ? spaces * JUSTIFIED_SPACE_SHRINK : 0;
    if (word > 0 && x + word > right + slack + 0.01 && x > left) endLine();
    x += word;
    word = 0;
  };

  for (const m of content.matchAll(INLINE_TOKEN_REGEX)) {
    const token = m[0];
    if (token.startsWith("<w:rPr")) {
      size = sizeOf(token) || defaultSize;
      bold = isOn("b", token);
    } else if (/^<w:r[ >]/.test(token)) {
      size = defaultSize;
      bold = false;
    } else if (token.startsWith("<w:tab")) {
      endWord();
      const stop = stops.find((s) => s.at > x + 0.01);
      if (!stop || stop.isLeft) {
        const next = stop ? stop.at : (Math.floor(x / 36 + 0.001) + 1) * 36;
        if (next > right) endLine();
        else x = next;
      }
    } else if (token.startsWith("<w:br")) {
      endWord();
      if (token.includes('w:type="page"')) breakAfter = true;
      else endLine();
    } else if (token === "<m:f>") {
      lineExtra = Math.max(lineExtra, size * 0.4);
    } else if (token.startsWith("<graphic")) {
      const [width, height] = Array.from(token.matchAll(/"([\d.]+)"/g), (v) => parseFloat(v[1]));
      if (token.includes('wrap="block"')) {
        blockHeight += height;
      } else if (token.includes('wrap="inline"')) {
        endWord();
        if (x + width > right + 0.01 && x > left) endLine();
        x += width;
        lineGraphic = Math.max(lineGraphic, height);
      }
    } else {
      const text = unescapeXml(m[1] ?? m[2] ?? "");
      for (const char of text) {
        const width = charWidthEm(char, bold) * size;
        if (char === " ") {
          endWord();
          x += width;
          spaces += width;
        } else {
          word += width;
          if (char === "-" || char === "–") endWord();
        }
        lineSize = Math.max(lineSize, size);
      }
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

export function countExamPages(
  xml: string,
  sectionXML: string,
  profile: DocxLayoutProfile,
  stylesXML = ""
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
  const pageHeight =
    (twips("w:h", pgSz, 16838) -
      twips("w:top", pgMar, profile.marginTopTwips) -
      twips("w:bottom", pgMar, profile.marginBottomTwips)) /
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
