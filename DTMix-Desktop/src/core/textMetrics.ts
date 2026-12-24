import { intAttribute } from "./layoutProfiles";
import { unescapeXml } from "./xmlUtils";

/**
 * Sizes of text, formulas and pictures as Word prints them. The page counter
 * and the layout of answer options both rely on these.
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
/** How far Times New Roman reaches above and below the baseline at single spacing, in em. */
export const TEXT_UP_EM = 0.891;
export const TEXT_DOWN_EM = 0.258;

function charWidthEm(char: string, bold: boolean): number {
  const marks = char.normalize("NFD");
  // Tone marks add no width, but the horn of ơ and ư does.
  const base = marks.includes("\u031b") ? (marks[0] + "\u031b").normalize("NFC") : marks[0];
  const other = OTHER_WIDTHS[base];
  if (other) return other[bold ? 1 : 0] / 1000;
  return ((bold ? BOLD_WIDTHS : REGULAR_WIDTHS)[base.charCodeAt(0) - 32] ?? 550) / 1000;
}

const GRAPHIC_REGEX =
  /<w:drawing\b[\s\S]*?<\/w:drawing>|<w:pict\b[\s\S]*?<\/w:pict>|<w:object\b[\s\S]*?<\/w:object>/g;
/** Replaces each picture or equation object by one empty tag with its size. */
export function flattenGraphics(xml: string): string {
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

/** Extent of a formula in em: its width, and its reach above and below the baseline. */
interface MathBox {
  width: number;
  up: number;
  down: number;
}

interface MathNode {
  name: string;
  tag: string;
  children: MathNode[];
  text: string;
}

const MATH_TOKEN_REGEX = /<(\/?)([\w]+:[\w]+)\b[^>]*?(\/?)>|([^<]+)/g;
const RELATIONS = "=≈≠<>≤≥→⇒⇔↔∼≃≡∝∈";
const BINARY_OPERATORS = "+-−±∓×·÷⋅∙";
/** Size of indices, and of the parts of an inline fraction, relative to the text around them. */
const SCRIPT_SCALE = 0.73;
const EMPTY_BOX: MathBox = { width: 0, up: 0, down: 0 };

function parseMath(xml: string): MathNode {
  const root: MathNode = { name: "", tag: "", children: [], text: "" };
  const open = [root];
  for (const m of xml.matchAll(MATH_TOKEN_REGEX)) {
    const parent = open[open.length - 1];
    if (m[4] !== undefined) {
      parent.text += unescapeXml(m[4]);
    } else if (m[1]) {
      if (open.length > 1) open.pop();
    } else {
      const node: MathNode = { name: m[2], tag: m[0], children: [], text: "" };
      parent.children.push(node);
      if (!m[3]) open.push(node);
    }
  }
  return root;
}

function child(node: MathNode, name: string): MathNode | undefined {
  return node.children.find((c) => c.name === name);
}

function property(node: MathNode, name: string): string | null {
  const properties = node.children.find((c) => c.name === `${node.name}Pr`);
  const found = properties && child(properties, name);
  return found ? (found.tag.match(/m:val="([^"]*)"/)?.[1] ?? "") : null;
}

function beside(boxes: MathBox[]): MathBox {
  return boxes.reduce(
    (sum, box) => ({
      width: sum.width + box.width,
      up: Math.max(sum.up, box.up),
      down: Math.max(sum.down, box.down),
    }),
    EMPTY_BOX
  );
}

/** Formulas stacked in rows, centred on the height of a minus sign. */
function stacked(rows: MathBox[]): MathBox {
  const height = rows.reduce((sum, row) => sum + Math.max(1.15, row.up + row.down + 0.2), 0);
  return {
    width: Math.max(0, ...rows.map((row) => row.width)),
    up: height / 2 + 0.25,
    down: height / 2 - 0.25,
  };
}

function mathCharBox(char: string, style: { upright: boolean; cambria: boolean; inScript: boolean }): MathBox {
  const up = /[acegm-suvwxyz∘]/.test(char) ? 0.47 : /[()[\]{}|]/.test(char) ? 0.75 : 0.68;
  const down = /[gjpqy()[\]{}|]/.test(char) ? 0.2 : 0;
  let width = charWidthEm(char, false);
  if (!style.upright) {
    // Word leaves room around operators, except in indices.
    if (RELATIONS.includes(char)) width = style.inScript ? 0.65 : 1.3;
    else if (BINARY_OPERATORS.includes(char)) width = style.inScript ? 0.65 : 1.2;
    else if (char === "/") width = 0.48;
    else if (/[a-z]/.test(char)) width *= 1.16;
    else if (/[0-9]/.test(char) && style.cambria) width = 0.555;
  }
  return { width, up, down };
}

function runStyle(run: MathNode, inScript: boolean) {
  const runProperties = child(run, "m:rPr");
  const fonts = child(run, "w:rPr") && child(child(run, "w:rPr")!, "w:rFonts");
  return {
    upright: runProperties !== undefined && child(runProperties, "m:nor") !== undefined,
    cambria: !fonts || fonts.tag.includes("Cambria Math"),
    inScript,
  };
}

function runText(run: MathNode): string {
  return run.children
    .filter((c) => c.name === "m:t" || c.name === "w:t")
    .map((c) => c.text)
    .join("");
}

function mathBox(node: MathNode | undefined, display = false, inScript = false): MathBox {
  if (!node) return EMPTY_BOX;
  const content = (of: MathNode) => beside(of.children.map((c) => mathBox(c, display, inScript)));
  const base = () => mathBox(child(node, "m:e"), display, inScript);
  const script = (name: string): MathBox => {
    const box = mathBox(child(node, name), false, true);
    return { width: box.width * SCRIPT_SCALE, up: box.up * SCRIPT_SCALE, down: box.down * SCRIPT_SCALE };
  };

  switch (node.name) {
    case "m:r":
    case "w:r": {
      const style = runStyle(node, inScript);
      return beside(Array.from(runText(node), (char) => mathCharBox(char, style)));
    }
    case "m:sSub":
    case "m:sSup":
    case "m:sSubSup":
    case "m:sPre": {
      const e = base();
      const sub = script("m:sub");
      const sup = script("m:sup");
      return {
        width: e.width + Math.max(sub.width, sup.width),
        up: Math.max(e.up, sup.width > 0 ? Math.max(0.4, e.up - 0.13) + sup.up : 0),
        down: Math.max(e.down, sub.width > 0 ? Math.max(0.2, e.down) + sub.down : 0),
      };
    }
    case "m:acc":
    case "m:bar":
    case "m:groupChr": {
      const e = base();
      const mark = property(node, "m:chr") ?? (node.name === "m:acc" ? "\u0302" : "");
      const height = node.name === "m:acc" && !/[\u20d6\u20d7\u2192]/.test(mark) ? 0.28 : 0.39;
      const isBelow = node.name !== "m:acc" && property(node, "m:pos") !== "top";
      return isBelow
        ? { ...e, down: e.down + height }
        : { ...e, up: e.up + height };
    }
    case "m:f": {
      if (property(node, "m:type") === "lin") {
        const line = beside([mathBox(child(node, "m:num")), mathBox(child(node, "m:den"))]);
        return { ...line, width: line.width + 0.5 };
      }
      const scale = display && !inScript ? 1 : SCRIPT_SCALE;
      const num = mathBox(child(node, "m:num"), false, scale < 1);
      const den = mathBox(child(node, "m:den"), false, scale < 1);
      const rise = Math.max(scale === 1 ? 0.8 : 0.585, 0.31 + scale * num.down);
      const drop = Math.max(scale === 1 ? 0.77 : 0.62, scale * den.up - 0.15);
      return {
        width: scale * Math.max(num.width, den.width) + 0.05,
        up: rise + scale * num.up,
        down: drop + scale * den.down,
      };
    }
    case "m:rad": {
      const e = base();
      const isTall = e.up + e.down > 1.1;
      return {
        width: e.width + 0.65,
        up: Math.max(1.05, e.up + (isTall ? 0.5 : 0.15)),
        down: Math.max(0.1, e.down),
      };
    }
    case "m:d": {
      const parts = node.children.filter((c) => c.name === "m:e").map((c) => mathBox(c, display, inScript));
      const inner = beside(parts);
      const isTall = inner.up > TEXT_UP_EM;
      return {
        width: inner.width + 0.9 + 0.3 * Math.max(0, parts.length - 1),
        up: isTall ? inner.up + 0.1 : Math.max(inner.up, 0.75),
        down: isTall ? inner.down + 0.1 : Math.max(inner.down, 0.2),
      };
    }
    case "m:nary": {
      const e = base();
      const sub = script("m:sub");
      const sup = script("m:sup");
      const isIntegral = /^$|[\u222b-\u2233]/.test(property(node, "m:chr") ?? "");
      const limits = Math.max(sub.width, sup.width);
      const isStacked = display && !isIntegral;
      const own = isIntegral
        ? { up: 1.11, down: 0.48 }
        : { up: isStacked ? 1.1 + sup.up : 0.85, down: isStacked ? 0.6 + sub.up + sub.down : 0.25 };
      return {
        width: (isStacked ? Math.max(1.2, limits) : (isIntegral ? 0.75 : 0.9) + limits) + e.width,
        up: Math.max(e.up, own.up),
        down: Math.max(e.down, own.down),
      };
    }
    case "m:func": {
      const name = mathBox(child(node, "m:fName"), display, inScript);
      const whole = beside([name, base()]);
      return { ...whole, width: whole.width + 0.17 };
    }
    case "m:limLow":
    case "m:limUpp": {
      const e = base();
      const limit = script("m:lim");
      const width = Math.max(e.width, limit.width);
      const reach = 0.17 + limit.up + limit.down;
      return node.name === "m:limLow"
        ? { width, up: e.up, down: e.down + reach }
        : { width, up: e.up + reach, down: e.down };
    }
    case "m:eqArr":
      return stacked(node.children.filter((c) => c.name === "m:e").map((c) => mathBox(c, display, inScript)));
    case "m:m": {
      const rows = node.children
        .filter((c) => c.name === "m:mr")
        .map((row) => beside(row.children.map((c) => mathBox(c, false, inScript))));
      const columns = Math.max(1, ...node.children.map((c) => c.children.filter((e) => e.name === "m:e").length));
      const box = stacked(rows);
      return { ...box, width: box.width + 0.8 * (columns - 1) };
    }
    default:
      return node.name.endsWith("Pr") ? EMPTY_BOX : content(node);
  }
}

/** Replaces each formula by empty tags with the size of its pieces; a line may end between them. */
export function flattenMath(paragraph: string): string {
  if (!paragraph.includes("<m:oMath")) return paragraph;
  const isDisplay = paragraph.includes("<m:oMathPara") && !/<w:t[ >]/.test(paragraph);
  return paragraph.replace(/<m:oMath>[\s\S]*?<\/m:oMath>|<m:oMath\s[^>]*>[\s\S]*?<\/m:oMath>/g, (xml) => {
    const pieces: MathBox[] = [EMPTY_BOX];
    const append = (box: MathBox) => pieces.push(beside([pieces.pop() ?? EMPTY_BOX, box]));
    const root = parseMath(xml).children[0];
    for (const node of root.children) {
      if (node.name !== "m:r") {
        append(mathBox(node, isDisplay));
        continue;
      }
      const style = runStyle(node, false);
      for (const char of runText(node)) {
        const isOperator = RELATIONS.includes(char) || BINARY_OPERATORS.includes(char);
        if (isOperator && pieces[pieces.length - 1].width > 0) pieces.push(EMPTY_BOX);
        append(mathCharBox(char, style));
      }
    }
    const size = (intAttribute("w:val", xml.match(/<w:sz\s[^>]*>/)?.[0] ?? "") ?? 0) / 2;
    return pieces
      .filter((box) => box.width > 0)
      .map((box) => {
        const [width, up, down] = [box.width, box.up, box.down].map((v) => v.toFixed(3));
        return `<math w="${width}" u="${up}" d="${down}" size="${size}"/>`;
      })
      .join("");
  });
}

/** One step along a line of text. Lengths are in points. */
export type InlinePiece =
  | { kind: "text"; char: string; width: number; size: number }
  | { kind: "math"; width: number; up: number; down: number; size: number }
  | { kind: "graphic"; width: number; height: number; wrap: string }
  | { kind: "tab" }
  | { kind: "break"; isPageBreak: boolean };

const INLINE_TOKEN_REGEX =
  /<w:rPr>[\s\S]*?<\/w:rPr>|<w:r[ >]|<w:t(?:\s[^>]*)?>([^<]*)<\/w:t>|<w:tab\/>|<w:br\b[^>]*>|<math\b[^>]*>|<graphic\b[^>]*>/g;

export function isOn(tag: string, xml: string): boolean {
  const m = xml.match(new RegExp(`<w:${tag}(?:\\s[^>]*)?/>`));
  return m !== null && !/w:val="(?:0|false|off)"/.test(m[0]);
}

/** Walks through runs whose pictures and formulas have been flattened. */
export function* inlinePieces(content: string, defaultSize: number, uniformSize?: number): Generator<InlinePiece> {
  let size = uniformSize ?? defaultSize;
  let bold = false;
  let scale = 1;
  const numbers = (token: string) => Array.from(token.matchAll(/"([\d.]+)"/g), (v) => parseFloat(v[1]));
  for (const m of content.matchAll(INLINE_TOKEN_REGEX)) {
    const token = m[0];
    if (token.startsWith("<w:rPr")) {
      const own = (intAttribute("w:val", token.match(/<w:sz\s[^>]*>/)?.[0] ?? "") ?? 0) / 2;
      size = uniformSize ?? (own || defaultSize);
      bold = isOn("b", token);
      scale = /<w:vertAlign\s+w:val="su/.test(token) ? 0.65 : 1;
    } else if (/^<w:r[ >]/.test(token)) {
      size = uniformSize ?? defaultSize;
      bold = false;
      scale = 1;
    } else if (token.startsWith("<w:tab")) {
      yield { kind: "tab" };
    } else if (token.startsWith("<w:br")) {
      yield { kind: "break", isPageBreak: token.includes('w:type="page"') };
    } else if (token.startsWith("<math")) {
      const [width, up, down, own] = numbers(token);
      const mathSize = uniformSize ?? (own || defaultSize);
      yield { kind: "math", width: width * mathSize, up: up * mathSize, down: down * mathSize, size: mathSize };
    } else if (token.startsWith("<graphic")) {
      const [width, height] = numbers(token);
      yield { kind: "graphic", width, height, wrap: token.match(/wrap="(\w+)"/)?.[1] ?? "inline" };
    } else {
      for (const char of unescapeXml(m[1] ?? "")) {
        yield { kind: "text", char, width: charWidthEm(char, bold) * size * scale, size };
      }
    }
  }
}

/** Width of runs set on one line, in points; infinite when they hold a line break. */
export function inlineWidth(runs: string, defaultSize: number, uniformSize?: number): number {
  let width = 0;
  for (const piece of inlinePieces(flattenMath(flattenGraphics(runs)), defaultSize, uniformSize)) {
    if (piece.kind === "break") return Infinity;
    if (piece.kind === "tab") width += 36;
    else if (piece.kind !== "graphic" || piece.wrap === "inline") width += piece.width;
  }
  return width;
}
