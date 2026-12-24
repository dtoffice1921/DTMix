import { DocxLayoutProfile } from "./types";
import {
  detectPart,
  foldVietnamese,
  isPartInstruction,
  isPrecededByDegreeOrUnit,
  isReddishColor,
} from "./wordImportService";

const XML_TOKEN_REGEX = /<\/?([A-Za-z_][A-Za-z0-9_.:-]*)(?:\s[^<>]*?)?\/?>/g;
const IGNORE_VISIBLE_TEXT_REGEX =
  /<mc:Fallback\b[^>]*>[\s\S]*?<\/mc:Fallback>|<w:delText\b[^>]*>[\s\S]*?<\/w:delText>|<w:instrText\b[^>]*>[\s\S]*?<\/w:instrText>/g;
const VISIBLE_TEXT_NODE_REGEX =
  /<(?:w|m):t(?:\s[^<>]*)?>([\s\S]*?)<\/(?:w|m):t>|(<w:(?:tab|br|cr)\b[^<>]*\/>|<\/w:(?:p|tc|tr)>)/g;
const RUN_BLOCK_REGEX = /<w:r\b[^>]*>(?:(?!<\/w:r>).)*?<\/w:r>/gs;
const YELLOW_HIGHLIGHT_REGEX =
  /<w:highlight\b(?=[^>]*w:val="yellow")[^>]*\/>|<w:highlight\b(?=[^>]*w:val="yellow")[^>]*>[\s\S]*?<\/w:highlight>/g;
const PAGE_BREAK_TAG_REGEX = /<w:br\b(?=[^<>]*w:type=["']page["'])[^<>]*\/>/g;
const RPR_BLOCK_REGEX = /<w:rPr\b[^>]*>[\s\S]*?<\/w:rPr>|<w:rPr\b[^>]*\/>/g;
const RFONTS_TAG_REGEX = /<w:rFonts\b[^>]*\/>/g;
const SZ_VAL_CHECK_REGEX = /<w:sz\b[^>]*w:val="(\d+)"/;
const SZ_ANY_TAG_REGEX = /<w:sz(?:Cs)?\b[^>]*\/>/g;
const RSTYLE_TAG_REGEX = /<w:rStyle\b[^>]*\/>/;
const LATE_RUN_PROPERTY_REGEX =
  /<w:(?:highlight|u|effect|bdr|shd|fitText|vertAlign|rtl|cs|em|lang)\b/;
const BARE_RUN_OPEN_REGEX = /<w:r(?:\s+(?:[^<>/"]|"[^<>"]*")*(?<!\/))?>(?!\s*<w:rPr\b)/g;
const SAFE_P_OPEN_REGEX = /<w:p(?:\s+(?:[^<>/"]|"[^<>"]*")*(?<!\/))?>/;
const PPR_BLOCK_REGEX = /<w:pPr\b[^>]*>[\s\S]*?<\/w:pPr>/;
const PPR_SELF_CLOSE_REGEX = /<w:pPr\b[^>]*\/>/g;
const PPR_PREFIX_REGEX = /^\s*(<w:pPr\b[^>]*>[\s\S]*?<\/w:pPr>|<w:pPr\b[^>]*\/>)/;
const NUMPR_BLOCK_REGEX = /<w:numPr\b[^>]*>[\s\S]*?<\/w:numPr>/g;
const NUMPR_ANY_REGEX = /<w:numPr\b[^>]*>[\s\S]*?<\/w:numPr>|<w:numPr\b[^>]*\/>/g;
const TABS_BLOCK_REGEX = /<w:tabs\b[^>]*>[\s\S]*?<\/w:tabs>|<w:tabs\b[^>]*\/>/g;
const PSTYLE_TAG_REGEX = /<w:pStyle\b[^>]*\/>/g;
const IND_TAG_REGEX = /<w:ind\b[^>]*\/>/g;
const SPACING_TAG_REGEX = /<w:spacing\b[^>]*\/>/g;
const JC_TAG_REGEX = /<w:jc\b[^>]*\/>/g;
const KEEP_TAG_REGEX =
  /<w:(?:keepNext|keepLines|pageBreakBefore)\b[^>]*\/>|<w:(?:keepNext|keepLines|pageBreakBefore)\b[^>]*>[\s\S]*?<\/w:(?:keepNext|keepLines|pageBreakBefore)>/g;
const T_TAG_CAPTURE_REGEX = /<w:t(?:\s+[^>]*)?>([\s\S]*?)<\/w:t>/g;
const EMPTY_RUN_REGEX =
  /<w:r\b[^>]*>(?:\s*(?:<w:rPr\b[^>]*\/>|<w:rPr\b[^>]*>[\s\S]*?<\/w:rPr>))?\s*<\/w:r>/g;
// A run that holds only a space keeps the words around it apart.
const EMPTY_TEXT_ONLY_RUN_REGEX = /<w:r\b[^>]*>\s*<w:t(?:\s+[^>]*)?><\/w:t>\s*<\/w:r>/g;
const LEADING_WS_RUN_REGEX = /^\s*<w:r\b[^>]*>(?:(?!<\/w:r>).)*?<\/w:r>\s*/s;
const TRAILING_WS_RUN_REGEX = /\s*<w:r\b[^>]*>(?:(?!<\/w:r>).)*?<\/w:r>\s*$/s;
const LEADING_TABS_IN_RUN_REGEX =
  /^(<w:r\b[^>]*>(?:\s*(?:<w:rPr\b[^>]*>(?:(?!<\/w:rPr>).)*<\/w:rPr>|<w:rPr\b[^>]*\/>))?)(?:\s*(?:<w:t\b[^>]*>\s*<\/w:t>|<w:t\b[^>]*\/>|<w:tab\b[^<>]*\/>))+/s;
const LEADING_SPACES_IN_FIRST_T_REGEX =
  /^(<w:r\b[^>]*>(?:\s*(?:<w:rPr\b[^>]*>(?:(?!<\/w:rPr>).)*<\/w:rPr>|<w:rPr\b[^>]*\/>))?\s*<w:t(?:\s[^<>]*)?>)\s+/s;
const TRAILING_TABS_IN_RUN_REGEX =
  /(?:\s*(?:<w:tab\b[^<>]*\/>|<w:t\b[^>]*>\s*<\/w:t>|<w:t\b[^>]*\/>))+\s*(<\/w:r>)$/s;
const ANY_TAB_TAG_REGEX = /<w:tab\b[^<>]*\/>/g;
const TAB_RUN_STRIP_REGEX = /<w:r\b[^>]*>(?:(?!<\/w:r>).)*?<w:tab\b[^>]*\/>(?:(?!<\/w:r>).)*?<\/w:r>/gs;
const TRAILING_MULTI_SPACE_REGEX = /(\s{2,})(<\/w:t>)/g;
const UNDERLINE_REGEX = /<w:u\b[^>]*\/>|<w:u\b[^>]*>[\s\S]*?<\/w:u>/g;
const COLOR_TAG_REGEX =
  /<w:color\b[^>]*\bw:val=["']([^"']+)["'][^>]*\/>|<w:color\b[^>]*\bw:val=["']([^"']+)["'][^>]*>\s*<\/w:color>/gi;
const DE_THI_PAGES_REGEX = /\(Đề thi có\s*\d*\s*trang\)/gi;
const FLD_BEGIN_REGEX = /<w:fldChar\b(?=[^>]*w:fldCharType="begin")[^>]*\/>/g;
const FLD_END_REGEX = /<w:fldChar\b(?=[^>]*w:fldCharType="end")[^>]*\/>/;
const QUESTION_NUMBER_DETECT_REGEX = /^(?:Câu|Question|Bài)\s*(\d+)(?:\s*\([^)]*\))?\s*[:：.]/i;
const QUESTION_STRIP_LABEL_REGEX =
  /^\s*(?:Câu|Question|Bài)\s*(?:\d+\s*([:：.])?|([:：.]))\s*(?:(\([^)]*(?:điểm|đ|diem)[^)]*\))\s*([:：.]?)\s*)?/i;
const PART_ID_REGEX = /(?:^|[\s\n\t]+)phan\s*([1-4]|iv|iii|ii|i)\b/i;
const FIRST_PARAGRAPH_INSERT_REGEX =
  /<w:p(?:\s+[^<>]*)?\/>|<w:p(?:\s+[^<>]*(?<!\/))?>(?:\s*(?:<w:pPr\b[^>]*\/>|<w:pPr\b[^>]*>[\s\S]*?<\/w:pPr>))?/;
const IMAGE_RUN_REGEX = /(<w:r\b[^>]*>(?:(?!<\/w:r>).)*?(?:<w:drawing\b|<w:pict\b|<pic:pic\b)[\s\S]*?<\/w:r>)/gs;
const IMAGE_DEPTH_TOKEN_REGEX = /<\/?(w:p|w:hyperlink|mc:AlternateContent)(?:\s[^<>]*?)?\/?>/g;
const INSTR_SPLIT_REGEX =
  /(?:^|[\n\r]|(?<=[.?!:;])\s*)(?:Câu|Question|Bài)\s*(\d+)(?:\s*\([^)]*\))?\s*[:：.]/;
const INLINE_OPTION_CHECK_REGEX =
  /(?:^|[\s\t]+|(?<=[;)\],])|(?<=\p{Ll}\.))([B-D]\s*[:.]|[b-d]\s*[:\)])/gu;
const INLINE_OPTION_CHECK_ALLOW_DOT_REGEX =
  /(?:^|[\s\t]+|(?<=[;)\],])|(?<=\p{Ll}\.))([B-D]\s*[:.]|[b-d]\s*[:\)\.] )/gu;
const INLINE_OPTION_CHECK_ALLOW_DOT_PATTERN =
  /(?:^|[\s\t]+|(?<=[;)\],])|(?<=\p{Ll}\.))([B-D]\s*[:.]|[b-d]\s*[:\)\.])/gu;
const CHOICE_STRIP_MC_REGEX = /^\s*[A-Da-d]\s*[:.]\s*/;
const CHOICE_STRIP_TF_REGEX = /^\s*[A-Da-d]\s*[:\)\.]\s*/;

export function escapeXml(text: string): string {
  return text
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

export function unescapeXml(text: string): string {
  return text
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'");
}

export function visibleText(xml: string): string {
  let cleaned = xml;
  if (
    cleaned.includes("<mc:Fallback") ||
    cleaned.includes("<w:delText") ||
    cleaned.includes("<w:instrText")
  ) {
    cleaned = cleaned.replace(IGNORE_VISIBLE_TEXT_REGEX, "");
  }
  const pieces: string[] = [];
  VISIBLE_TEXT_NODE_REGEX.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = VISIBLE_TEXT_NODE_REGEX.exec(cleaned)) !== null) {
    if (m[1] !== undefined) {
      pieces.push(unescapeXml(m[1]));
    } else if (m[2] !== undefined) {
      pieces.push(" ");
    }
  }
  return pieces.join("").replace(/\s+/g, " ");
}

export function normalizedContent(text: string): string {
  return foldVietnamese(text).replace(/\s+/g, " ").trim();
}

export function partIdentifier(text: string): string | null {
  const folded = foldVietnamese(text);
  const match = folded.match(PART_ID_REGEX);
  if (!match) return null;
  const num = match[1].toLowerCase();
  if (num === "1") return "i";
  if (num === "2") return "ii";
  if (num === "3") return "iii";
  if (num === "4") return "iv";
  return num;
}

export function samePart(first: string, second: string): boolean {
  const firstID = partIdentifier(first);
  const secondID = partIdentifier(second);
  if (firstID && secondID) return firstID === secondID;
  return normalizedContent(first) === normalizedContent(second);
}

export function uniquePreservingOrder(values: string[]): string[] {
  const result: string[] = [];
  for (const v of values) {
    if (!result.some((existing) => samePart(existing, v))) {
      result.push(v);
    }
  }
  return result;
}

export function detectedQuestionNumber(text: string): number | null {
  const m = text.match(QUESTION_NUMBER_DETECT_REGEX);
  if (!m) return null;
  const n = parseInt(m[1], 10);
  return Number.isNaN(n) ? null : n;
}

export function isOptionOrAssertionText(text: string, allowDotAssertion = false): boolean {
  const trimmed = text.trim();
  if (
    /^[A-D]\s*[:.]/.test(trimmed) ||
    (allowDotAssertion ? /^[a-d]\s*[:\)\.]/.test(trimmed) : /^[a-d]\s*[:\)]/.test(trimmed))
  ) {
    return true;
  }
  const regex = allowDotAssertion ? INLINE_OPTION_CHECK_ALLOW_DOT_PATTERN : INLINE_OPTION_CHECK_REGEX;
  try {
    regex.lastIndex = 0;
    let m: RegExpExecArray | null;
    while ((m = regex.exec(trimmed)) !== null) {
      if (!isPrecededByDegreeOrUnit(trimmed, m.index)) {
        const after = trimmed
          .slice(m.index + m[0].length)
          .replace(/^[ \t\r\n.,;:]+|[ \t\r\n.,;:]+$/g, "");
        if (after !== "") return true;
      }
      if (m[0].length === 0) regex.lastIndex++;
    }
    return false;
  } finally {
    regex.lastIndex = 0;
  }
}

function splitBlockIfInstructionAndQuestion(block: string): string[] {
  if (!block.startsWith("<w:p")) return [block];
  const text = visibleText(block).trim();
  const qMatch = text.match(INSTR_SPLIT_REGEX);
  if (!qMatch || qMatch.index === undefined || qMatch.index === 0 || !isPartInstruction(text)) {
    return [block];
  }

  const runMatches = Array.from(block.matchAll(RUN_BLOCK_REGEX));
  if (runMatches.length === 0) return [block];

  let splitIndex = -1;
  for (let i = 0; i < runMatches.length; i++) {
    const runText = visibleText(runMatches[i][0]);
    if (INSTR_SPLIT_REGEX.test(runText)) {
      splitIndex = i;
      break;
    }
  }
  if (splitIndex <= 0) return [block];
  const splitPoint = runMatches[splitIndex].index;
  const paragraphEnd = block.lastIndexOf("</w:p>");
  if (splitPoint === undefined || paragraphEnd === -1) return [block];

  const openTag = block.match(/<w:p\b[^>]*>/)?.[0] ?? "<w:p>";
  const pPrMatch = block.match(PPR_BLOCK_REGEX);
  let pPr = "<w:pPr/>";
  let bodyStart = (block.indexOf(">") >= 0 ? block.indexOf(">") + 1 : 0);
  if (pPrMatch && pPrMatch.index !== undefined) {
    pPr = pPrMatch[0];
    bodyStart = pPrMatch.index + pPrMatch[0].length;
  }
  if (bodyStart > splitPoint || splitPoint > paragraphEnd) return [block];

  const p1Body = block.slice(bodyStart, splitPoint);
  const p2Body = block.slice(splitPoint, paragraphEnd);
  return [`${openTag}${pPr}${p1Body}</w:p>`, `${openTag}${pPr}${p2Body}</w:p>`];
}

export function splitParagraphAtSoftBreaks(block: string): string[] {
  if (!block.startsWith("<w:p") || block.startsWith("<w:pPr") || !block.includes("<w:br")) {
    return [block];
  }
  const openMatch = block.match(/<w:p(?:\s+[^<>]*(?<!\/))?>/);
  const pClose = block.lastIndexOf("</w:p>");
  if (!openMatch || openMatch.index === undefined || pClose === -1) return [block];
  const openEnd = openMatch.index + openMatch[0].length;
  if (openEnd > pClose) return [block];

  const openTag = openMatch[0];
  const afterOpen = block.slice(openEnd, pClose);
  const pPrMatch = afterOpen.match(PPR_PREFIX_REGEX);
  const pPr = pPrMatch ? pPrMatch[1] : "";
  const inner = pPrMatch ? afterOpen.slice(pPrMatch[1].length) : afterOpen;
  const continuationPPr = pPr.includes("<w:numPr") ? pPr.replace(NUMPR_ANY_REGEX, "") : pPr;

  const stack: string[] = [];
  let directRunOpen = "";
  let directRunRPr = "";
  let capturingDirectRPr = false;
  let directRPrStart = -1;

  const rawBodies: string[] = [];
  let segmentPrefix = "";
  let segmentStart = 0;

  XML_TOKEN_REGEX.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = XML_TOKEN_REGEX.exec(inner)) !== null) {
    const token = m[0];
    const name = m[1];
    const isClosing = token.startsWith("</");
    const isSelfClosing = token.endsWith("/>");
    const isSoftBreak =
      name === "w:br" && isSelfClosing && !/w:type\s*=\s*["'](?:page|column)["']/i.test(token);

    if (isSoftBreak && stack.length === 0) {
      rawBodies.push(segmentPrefix + inner.slice(segmentStart, m.index));
      segmentPrefix = "";
      segmentStart = m.index + token.length;
      continue;
    }
    if (isSoftBreak && stack.length === 1 && stack[0] === "w:r") {
      rawBodies.push(segmentPrefix + inner.slice(segmentStart, m.index) + "</w:r>");
      segmentPrefix = directRunOpen + directRunRPr;
      segmentStart = m.index + token.length;
      continue;
    }

    if (isClosing) {
      if (
        capturingDirectRPr &&
        name === "w:rPr" &&
        stack.length === 2 &&
        stack[0] === "w:r" &&
        stack[1] === "w:rPr" &&
        directRPrStart >= 0
      ) {
        directRunRPr = inner.slice(directRPrStart, m.index + token.length);
        capturingDirectRPr = false;
        directRPrStart = -1;
      } else if (name === "w:r" && stack.length === 1 && stack[0] === "w:r") {
        directRunOpen = "";
        directRunRPr = "";
        capturingDirectRPr = false;
        directRPrStart = -1;
      }
      if (stack.length > 0) stack.pop();
    } else if (isSelfClosing) {
      if (stack.length === 1 && stack[0] === "w:r" && name === "w:rPr") {
        directRunRPr = token;
      }
    } else {
      if (stack.length === 0 && name === "w:r") {
        directRunOpen = token;
        directRunRPr = "";
        capturingDirectRPr = false;
        directRPrStart = -1;
      } else if (stack.length === 1 && stack[0] === "w:r" && name === "w:rPr") {
        capturingDirectRPr = true;
        directRPrStart = m.index;
      }
      stack.push(name);
    }
  }
  rawBodies.push(segmentPrefix + inner.slice(segmentStart));
  if (rawBodies.length <= 1) return [block];

  const paragraphs: string[] = [];
  for (const rawBody of rawBodies) {
    const cleanedBody = rawBody.replace(EMPTY_RUN_REGEX, "");
    const hasVisible = visibleText(cleanedBody).trim() !== "";
    const hasVisual =
      cleanedBody.includes("<w:drawing") ||
      cleanedBody.includes("<m:oMath") ||
      cleanedBody.includes("<w:pict") ||
      cleanedBody.includes("<w:object");
    if (!hasVisible && !hasVisual) continue;
    const segPPr = paragraphs.length === 0 ? pPr : continuationPPr;
    paragraphs.push(`${openTag}${segPPr}${cleanedBody}</w:p>`);
  }

  const shouldSplit =
    paragraphs.length > 1 &&
    paragraphs.slice(1).some((p) => {
      const lineText = visibleText(p).trim();
      return isOptionOrAssertionText(lineText) || detectedQuestionNumber(lineText) !== null;
    });
  return shouldSplit ? paragraphs : [block];
}

export function topLevelXMLBlocks(xml: string): string[] {
  // Needs its own regex: pushNormalized() ends up in splitParagraphAtSoftBreaks(),
  // which also scans with XML_TOKEN_REGEX and leaves lastIndex at 0. Sharing it
  // restarts this loop from the beginning forever on any paragraph with a <w:br>.
  const tokenRegex = new RegExp(XML_TOKEN_REGEX.source, XML_TOKEN_REGEX.flags);
  const stack: string[] = [];
  let blockStart: number | null = null;
  const blocks: string[] = [];
  const pushNormalized = (blk: string) => {
    for (const b1 of splitBlockIfInstructionAndQuestion(blk)) {
      for (const b2 of splitParagraphAtSoftBreaks(b1)) {
        blocks.push(b2);
      }
    }
  };

  let m: RegExpExecArray | null;
  while ((m = tokenRegex.exec(xml)) !== null) {
    const token = m[0];
    const name = m[1];
    if (token.startsWith("</")) {
      if (stack.length > 0) stack.pop();
      if (stack.length === 0 && blockStart !== null) {
        pushNormalized(xml.slice(blockStart, m.index + token.length));
        blockStart = null;
      }
    } else if (token.endsWith("/>")) {
      if (stack.length === 0) {
        if (blockStart !== null) {
          pushNormalized(xml.slice(blockStart, m.index));
          blockStart = null;
        }
        blocks.push(token);
      }
    } else {
      if (stack.length === 0) blockStart = m.index;
      stack.push(name);
    }
  }
  if (blockStart !== null && blockStart < xml.length) {
    pushNormalized(xml.slice(blockStart));
  }
  return blocks;
}

export function stripAnswerFormatting(xml: string): string {
  let result = xml;
  if (result.includes("<w:u")) {
    result = result.replace(UNDERLINE_REGEX, "");
  }
  if (result.includes("yellow")) {
    result = result.replace(YELLOW_HIGHLIGHT_REGEX, "");
  }
  if (result.includes("<w:color")) {
    const matches = Array.from(result.matchAll(COLOR_TAG_REGEX)).reverse();
    for (const m of matches) {
      const colorValue = m[1] ?? m[2] ?? "";
      if (colorValue && isReddishColor(colorValue) && m.index !== undefined) {
        result = result.slice(0, m.index) + result.slice(m.index + m[0].length);
      }
    }
  }
  return result;
}

function removingManualPageBreaks(xml: string): string {
  const matches = Array.from(xml.matchAll(PAGE_BREAK_TAG_REGEX));
  if (matches.length === 0) return xml;

  const removalRanges: Array<[number, number]> = [];
  for (const m of matches) {
    if (m.index === undefined) continue;
    const brStart = m.index;
    const brEnd = brStart + m[0].length;
    const pStart = xml.lastIndexOf("<w:p", brStart);
    const pEnd = xml.indexOf("</w:p>", brEnd);
    if (pStart !== -1 && pEnd !== -1) {
      const charAfterP = xml[pStart + 4] ?? "";
      const isValidPOpen = charAfterP === ">" || /\s/.test(charAfterP);
      if (isValidPOpen) {
        const fullEnd = pEnd + "</w:p>".length;
        const pXML = xml.slice(pStart, fullEnd);
        const hasVisual =
          pXML.includes("<w:drawing") ||
          pXML.includes("<m:oMath") ||
          pXML.includes("<w:pict") ||
          pXML.includes("<w:object") ||
          pXML.includes("<w:sectPr");
        const hasText = visibleText(pXML).trim() !== "";
        if (!hasVisual && !hasText) {
          const last = removalRanges[removalRanges.length - 1];
          if (!last || Math.max(last[0], pStart) >= Math.min(last[1], fullEnd)) {
            removalRanges.push([pStart, fullEnd]);
          }
          continue;
        }
      }
    }
    removalRanges.push([brStart, brEnd]);
  }

  removalRanges.sort((a, b) => a[0] - b[0]);
  const chunks: string[] = [];
  let cursor = 0;
  for (const [start, end] of removalRanges) {
    if (start >= cursor) {
      if (start > cursor) chunks.push(xml.slice(cursor, start));
      cursor = end;
    }
  }
  if (cursor < xml.length) chunks.push(xml.slice(cursor));
  return chunks.join("");
}

function simplifyingSectionPagesFields(xml: string): string {
  let result = xml;
  let searchStart = 0;
  while (searchStart < result.length) {
    FLD_BEGIN_REGEX.lastIndex = searchStart;
    const beginMatch = FLD_BEGIN_REGEX.exec(result);
    if (!beginMatch) break;
    const beginStart = beginMatch.index;
    const afterBegin = beginStart + beginMatch[0].length;

    const endSlice = result.slice(afterBegin);
    const endMatch = endSlice.match(FLD_END_REGEX);
    if (!endMatch || endMatch.index === undefined) break;
    const endAbs = afterBegin + endMatch.index + endMatch[0].length;
    const fieldXML = result.slice(beginStart, endAbs);
    const folded = foldVietnamese(fieldXML);
    if (folded.includes("sectionpages") || folded.includes("numpages")) {
      const textMatch = fieldXML.match(/<w:t(?:\s+[^>]*)?>([\s\S]*?)<\/w:t>/);
      if (textMatch) {
        const cachedValue = textMatch[1];
        const simpleField = `<w:fldSimple w:instr="SECTIONPAGES"><w:r><w:rPr><w:i/></w:rPr><w:t>${cachedValue}</w:t></w:r></w:fldSimple>`;
        result = result.slice(0, beginStart) + simpleField + result.slice(endAbs);
        searchStart = beginStart + simpleField.length;
        continue;
      }
    }
    searchStart = endAbs;
  }
  FLD_BEGIN_REGEX.lastIndex = 0;
  return result;
}

export function cleanExamFormatting(
  xml: string,
  pageCount = 4,
  stripUnderlines = false,
  stripManualPageBreaks = false
): string {
  let result = xml;
  if (stripUnderlines) {
    result = stripAnswerFormatting(result);
  } else if (result.includes("yellow")) {
    result = result.replace(YELLOW_HIGHLIGHT_REGEX, "");
  }
  if (stripManualPageBreaks) {
    if (result.includes('w:type="page"') || result.includes("w:type='page'")) {
      result = removingManualPageBreaks(result);
    }
    if (result.includes("<w:lastRenderedPageBreak/>")) {
      result = result.replace(/<w:lastRenderedPageBreak\/>/g, "");
    }
  }
  if (result.includes(' w:dirty="true"')) {
    result = result.replace(/ w:dirty="true"/g, "");
  }
  if (result.includes("<w:fldChar")) {
    result = simplifyingSectionPagesFields(result);
  }
  if (result.includes("(Đề thi có") || result.includes("Đề thi có")) {
    result = result.replace(DE_THI_PAGES_REGEX, () => `(Đề thi có ${pageCount} trang)`);
  }
  return result;
}

export function normalizeTypography(xml: string, profile: DocxLayoutProfile): string {
  const halfPts = Math.max(24, profile.fontSizePt * 2);
  const defaultFont =
    '<w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="Times New Roman" w:cs="Times New Roman"/>';
  const defaultSize = `<w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/>`;
  const fontAndSize = defaultFont + defaultSize;

  let pass1 = xml;
  const rPrMatches = Array.from(xml.matchAll(RPR_BLOCK_REGEX));
  if (rPrMatches.length > 0) {
    const chunks: string[] = [];
    let cursor = 0;
    for (const m of rPrMatches) {
      if (m.index === undefined) continue;
      if (m.index > cursor) chunks.push(xml.slice(cursor, m.index));
      let properties = m[0];
      if (properties.endsWith("/>")) {
        chunks.push(`<w:rPr>${fontAndSize}</w:rPr>`);
        cursor = m.index + m[0].length;
        continue;
      }
      if (properties.includes("<w:rFonts")) {
        properties = properties.replace(RFONTS_TAG_REGEX, "");
      }
      let hasTinyHiddenSize = false;
      if (properties.includes("<w:sz")) {
        const szM = properties.match(SZ_VAL_CHECK_REGEX);
        if (szM) {
          const pts = parseInt(szM[1], 10);
          if (!Number.isNaN(pts) && pts < 16) hasTinyHiddenSize = true;
        }
      }
      const hasExplicitSize = properties.includes("<w:sz");
      if (profile.forceUniformFontSize && !hasTinyHiddenSize && hasExplicitSize) {
        properties = properties.replace(SZ_ANY_TAG_REGEX, "");
      }
      if (properties.includes("<w:rStyle")) {
        const rStyleM = properties.match(RSTYLE_TAG_REGEX);
        if (rStyleM && rStyleM.index !== undefined) {
          const pos = rStyleM.index + rStyleM[0].length;
          properties = properties.slice(0, pos) + defaultFont + properties.slice(pos);
        }
      } else {
        const openEnd = properties.indexOf(">");
        if (openEnd !== -1) {
          properties = properties.slice(0, openEnd + 1) + defaultFont + properties.slice(openEnd + 1);
        }
      }

      if ((profile.forceUniformFontSize && !hasTinyHiddenSize) || !hasExplicitSize) {
        const lateM = properties.match(LATE_RUN_PROPERTY_REGEX);
        if (lateM && lateM.index !== undefined) {
          properties =
            properties.slice(0, lateM.index) + defaultSize + properties.slice(lateM.index);
        } else {
          const closeIdx = properties.indexOf("</w:rPr>");
          if (closeIdx !== -1) {
            properties = properties.slice(0, closeIdx) + defaultSize + properties.slice(closeIdx);
          }
        }
      }
      chunks.push(properties);
      cursor = m.index + m[0].length;
    }
    if (cursor < xml.length) chunks.push(xml.slice(cursor));
    pass1 = chunks.join("");
  }

  const bareMatches = Array.from(pass1.matchAll(BARE_RUN_OPEN_REGEX));
  if (bareMatches.length > 0) {
    const inserted = `<w:rPr>${fontAndSize}</w:rPr>`;
    const chunks: string[] = [];
    let cursor = 0;
    for (const m of bareMatches) {
      if (m.index === undefined) continue;
      const end = m.index + m[0].length;
      chunks.push(pass1.slice(cursor, end));
      chunks.push(inserted);
      cursor = end;
    }
    if (cursor < pass1.length) chunks.push(pass1.slice(cursor));
    return chunks.join("");
  }
  return pass1;
}

export function sanitizeDocumentBody(xml: string): string {
  const bodyStartTag = "<w:body>";
  const bodyEndTag = "</w:body>";
  const bsIdx = xml.indexOf(bodyStartTag);
  const beIdx = xml.lastIndexOf(bodyEndTag);
  let prefix = "";
  let body = xml;
  let suffix = "";
  if (bsIdx !== -1 && beIdx !== -1 && bsIdx + bodyStartTag.length <= beIdx) {
    const start = bsIdx + bodyStartTag.length;
    prefix = xml.slice(0, start);
    body = xml.slice(start, beIdx);
    suffix = xml.slice(beIdx);
  }
  if (!body.includes("<w:r")) return xml;

  const blocks = topLevelXMLBlocks(body);
  let changed = false;
  let i = 0;
  while (i < blocks.length) {
    if (blocks[i].startsWith("<w:r")) {
      let j = i + 1;
      while (j < blocks.length && blocks[j].startsWith("<w:r")) j++;
      if (j < blocks.length && blocks[j].startsWith("<w:p")) {
        const combinedRuns = blocks.slice(i, j).join("");
        let pTag = blocks[j];
        const pPrEndIdx = pTag.indexOf("</w:pPr>");
        const pPrSelfIdx = pTag.indexOf("<w:pPr/>");
        if (pPrEndIdx !== -1) {
          const ins = pPrEndIdx + "</w:pPr>".length;
          pTag = pTag.slice(0, ins) + combinedRuns + pTag.slice(ins);
        } else if (pPrSelfIdx !== -1) {
          const ins = pPrSelfIdx + "<w:pPr/>".length;
          pTag = pTag.slice(0, ins) + combinedRuns + pTag.slice(ins);
        } else {
          const pOpenMatch = pTag.match(SAFE_P_OPEN_REGEX);
          if (pOpenMatch && pOpenMatch.index !== undefined) {
            const ins = pOpenMatch.index + pOpenMatch[0].length;
            pTag = pTag.slice(0, ins) + combinedRuns + pTag.slice(ins);
          } else if (pTag.startsWith("<w:p") && pTag.endsWith("/>")) {
            pTag = `<w:p>${combinedRuns}</w:p>`;
          }
        }
        blocks[j] = pTag;
        blocks.splice(i, j - i);
        changed = true;
        continue;
      }
    }
    i++;
  }
  if (!changed) return xml;
  return prefix + blocks.join("") + suffix;
}

export function isWhitespaceOrTabOnlyFragment(fragment: string): boolean {
  const hasVisual =
    fragment.includes("<w:drawing") ||
    fragment.includes("<m:oMath") ||
    fragment.includes("<w:pict") ||
    fragment.includes("<w:object");
  if (hasVisual) return false;
  return visibleText(fragment).trim() === "";
}

export function containsActualImage(xml: string): boolean {
  return (
    xml.includes("<w:drawing") ||
    xml.includes("<pic:pic") ||
    xml.includes("<a:blip") ||
    (xml.includes("<v:imagedata") &&
      !xml.includes('ProgID="Equation') &&
      !xml.includes("o:ole=") &&
      !xml.includes("Equation.DSMT4")) ||
    (xml.includes("<w:pict") &&
      !xml.includes('ProgID="Equation') &&
      !xml.includes("o:ole=") &&
      !xml.includes("Equation.DSMT4"))
  );
}

/** Pictures no taller than a line or two are symbols and formulas within the text. */
const MAX_SYMBOL_HEIGHT_PT = 30;

function holdsOnlySymbols(xml: string): boolean {
  const heights = [
    ...Array.from(xml.matchAll(/<wp:extent\b[^>]*\bcy="(\d+)"/g), (m) => Number(m[1]) / 12700),
    ...Array.from(xml.matchAll(/[";]\s*height:\s*([\d.]+)pt/g), (m) => Number(m[1])),
  ];
  return heights.length > 0 && Math.max(...heights) <= MAX_SYMBOL_HEIGHT_PT;
}

export function isImageParagraph(xml: string): boolean {
  if (!containsActualImage(xml)) return false;
  const text = visibleText(xml).trim();
  if (text !== "" && holdsOnlySymbols(xml)) return false;
  return text.length <= 35;
}

/** "Hình 2. Đồ thị…" at any length, but not a sentence such as "Hình 2 mô tả…". */
const NUMBERED_CAPTION_REGEX = /^(?:hinh(?: ve| anh)?|anh|do thi|bieu do|so do|bang)\s+\d+(?:[.,]\d+)*[a-z]?\s*(?:[.:)\-–—]|$)/;

export function isCaptionParagraph(text: string): boolean {
  const trimmed = text.trim();
  if (!trimmed || trimmed.length > 200) return false;
  const folded = foldVietnamese(trimmed);
  if (NUMBERED_CAPTION_REGEX.test(folded)) return true;
  if (trimmed.length > 40) return false;
  const prefixes = ["hinh ", "hinh.", "hinh:", "do thi ", "do thi.", "so do ", "bang "];
  return prefixes.some((p) => folded.startsWith(p));
}

export function splitStemIfContainsImage(xml: string): string[] {
  if (!xml.startsWith("<w:p") || !containsActualImage(xml)) return [xml];
  if (visibleText(xml).trim().length <= 25) return [xml];

  const matches = Array.from(xml.matchAll(IMAGE_RUN_REGEX));
  const target = matches.find((m) => {
    const runXML = m[0];
    const isPureTextbox =
      runXML.includes("<w:txbxContent") && !runXML.includes("<pic:pic") && !runXML.includes("<a:blip");
    return !isPureTextbox && !holdsOnlySymbols(runXML);
  });
  if (!target || target.index === undefined) return [xml];

  const beforeImg = xml.slice(0, target.index);
  let pDepth = 0;
  let hyperlinkDepth = 0;
  let altContentDepth = 0;
  IMAGE_DEPTH_TOKEN_REGEX.lastIndex = 0;
  let tm: RegExpExecArray | null;
  while ((tm = IMAGE_DEPTH_TOKEN_REGEX.exec(beforeImg)) !== null) {
    const token = tm[0];
    const name = tm[1];
    if (token.startsWith("</")) {
      if (name === "w:p") pDepth--;
      else if (name === "w:hyperlink") hyperlinkDepth--;
      else altContentDepth--;
    } else if (!token.endsWith("/>")) {
      if (name === "w:p") pDepth++;
      else if (name === "w:hyperlink") hyperlinkDepth++;
      else altContentDepth++;
    }
  }
  if (pDepth !== 1 || hyperlinkDepth !== 0 || altContentDepth !== 0) return [xml];
  // A picture anchored in front of the text goes below it, as the others do.
  if (visibleText(`${beforeImg}</w:p>`).trim() === "") {
    const text = xml.slice(0, target.index) + xml.slice(target.index + target[0].length);
    if (visibleText(text).trim() !== "") return [...splitStemIfContainsImage(text), `<w:p>${target[0]}</w:p>`];
  }
  return [`${beforeImg}</w:p>`, `<w:p>${xml.slice(target.index)}`];
}

function splitParagraphHeaderAndBody(xml: string): { prefix: string; body: string } {
  const pPrM = xml.match(PPR_BLOCK_REGEX);
  if (pPrM && pPrM.index !== undefined) {
    const end = pPrM.index + pPrM[0].length;
    return { prefix: xml.slice(0, end), body: xml.slice(end) };
  }
  const openM = xml.match(SAFE_P_OPEN_REGEX);
  if (openM && openM.index !== undefined) {
    const end = openM.index + openM[0].length;
    return { prefix: xml.slice(0, end), body: xml.slice(end) };
  }
  return { prefix: "", body: xml };
}

function countLeadingTabsBeforeText(body: string): number {
  if (!body.includes("<w:tab")) return 0;
  let tabs = 0;
  try {
    XML_TOKEN_REGEX.lastIndex = 0;
    let m: RegExpExecArray | null;
    while ((m = XML_TOKEN_REGEX.exec(body)) !== null) {
      const token = m[0];
      const name = m[1];
      if (name === "w:tab" && !token.startsWith("</")) {
        tabs++;
      } else if (name === "w:t" && !token.startsWith("</") && !token.endsWith("/>")) {
        const textStart = m.index + token.length;
        const closeIdx = body.indexOf("</w:t>", textStart);
        if (closeIdx !== -1 && body.slice(textStart, closeIdx).trim() !== "") {
          return tabs;
        }
      } else if (name === "w:drawing" || name === "w:pict" || name === "m:oMath") {
        return tabs;
      }
    }
    return tabs;
  } finally {
    XML_TOKEN_REGEX.lastIndex = 0;
  }
}

function firstNonEmptyTextValue(body: string): string {
  for (const m of body.matchAll(/<w:t(?:\s+[^>]*)?>([\s\S]*?)<\/w:t>/g)) {
    const val = unescapeXml(m[1]);
    if (val.trim() !== "") return val;
  }
  return "";
}

export function stripLeadingTabsInStem(xml: string, alsoStripLeadingSpaces = false): string {
  if (!xml.includes("<w:tab") && !alsoStripLeadingSpaces) return xml;
  const { prefix, body: initialBody } = splitParagraphHeaderAndBody(xml);
  let body = initialBody;

  while (true) {
    const m = body.match(LEADING_WS_RUN_REGEX);
    if (!m || m[0].length === 0) break;
    if (!isWhitespaceOrTabOnlyFragment(m[0])) break;
    body = body.slice(m[0].length);
  }

  body = body.replace(LEADING_TABS_IN_RUN_REGEX, "$1");
  if (alsoStripLeadingSpaces) {
    body = body.replace(LEADING_SPACES_IN_FIRST_T_REGEX, "$1");
  }
  return prefix + body;
}

/**
 * A number typed as a formula of its own in a centred cell is set as a display
 * formula, which some word processors surround with empty lines. Written as an
 * inline formula it looks the same and keeps the row at its height in all of them.
 */
function inliningPlainFormulas(tableXML: string): string {
  if (!tableXML.includes("<m:oMathPara")) return tableXML;
  return tableXML.replace(/<w:p[ >](?:(?!<\/w:p>)[\s\S])*<\/w:p>/g, (paragraph) => {
    const isTall = /<m:(?:f|nary|limLow|limUpp|m|eqArr)>/.test(paragraph);
    if (isTall || !/<w:jc\s+w:val="center"/.test(paragraph)) return paragraph;
    return paragraph
      .replace(/<m:oMathParaPr\b[^>]*\/>|<m:oMathParaPr\b[^>]*>[\s\S]*?<\/m:oMathParaPr>/g, "")
      .replace(/<\/?m:oMathPara(?:\s[^>]*)?>/g, "");
  });
}

export function cleanStemParagraph(xml: string, profile: DocxLayoutProfile): string {
  if (xml.startsWith("<w:tbl")) return inliningPlainFormulas(xml);
  const isCentered = /<w:jc\s+w:val="center"/.test(xml) || /<w:pStyle\s+w:val="Caption"/.test(xml);
  let cleanXml = xml;
  if (cleanXml.includes("<w:numPr")) cleanXml = cleanXml.replace(NUMPR_BLOCK_REGEX, "");
  if (cleanXml.includes("<w:pStyle")) cleanXml = cleanXml.replace(PSTYLE_TAG_REGEX, "");
  if (cleanXml.includes("<w:ind")) cleanXml = cleanXml.replace(IND_TAG_REGEX, "");
  if (cleanXml.includes("<w:spacing")) cleanXml = cleanXml.replace(SPACING_TAG_REGEX, "");
  if (cleanXml.includes("<w:tabs")) cleanXml = cleanXml.replace(TABS_BLOCK_REGEX, "");
  if (cleanXml.includes("<w:jc")) cleanXml = cleanXml.replace(JC_TAG_REGEX, "");
  if (
    cleanXml.includes("<w:keepNext") ||
    cleanXml.includes("<w:keepLines") ||
    cleanXml.includes("<w:pageBreakBefore")
  ) {
    cleanXml = cleanXml.replace(KEEP_TAG_REGEX, "");
  }

  const hasImage = isImageParagraph(cleanXml);
  const visText = visibleText(cleanXml);
  const isCaption = isCaptionParagraph(visText);

  let isRightAlignedNote = false;
  if (!hasImage) {
    const { body: bodyPart } = splitParagraphHeaderAndBody(cleanXml);
    const leadingTabCount = countLeadingTabsBeforeText(bodyPart);
    const hasTrailingOrMidTabs = bodyPart.split("<w:tab").length - 1 > leadingTabCount;
    const rawFirstText = firstNonEmptyTextValue(bodyPart);
    const leadingSpaces = rawFirstText.match(/^ */)?.[0].length ?? 0;
    if (!hasTrailingOrMidTabs && (leadingTabCount >= 2 || leadingSpaces >= 10) && visText.trim() !== "") {
      isRightAlignedNote = true;
      cleanXml = stripLeadingTabsInStem(cleanXml, true);
    } else if (leadingTabCount > 0) {
      cleanXml = stripLeadingTabsInStem(cleanXml, false);
    }
  }

  const jcVal = hasImage || isCaption || isCentered ? "center" : isRightAlignedNote ? "right" : "both";
  if (hasImage) {
    cleanXml = cleanXml.replace(TAB_RUN_STRIP_REGEX, "");
    cleanXml = cleanXml.replace(/<wp:align>left<\/wp:align>/g, "<wp:align>center</wp:align>");
  }

  const lineSpacing = Math.max(240, profile.lineSpacing240);
  const standardElements = `<w:spacing w:before="${profile.stemBeforeTwips}" w:after="${profile.stemAfterTwips}" w:line="${lineSpacing}" w:lineRule="auto"/><w:ind w:left="0" w:right="0" w:firstLine="0"/><w:jc w:val="${jcVal}"/>`;

  const pPrMatch = cleanXml.match(PPR_BLOCK_REGEX);
  if (pPrMatch && pPrMatch.index !== undefined) {
    const closeIdx = cleanXml.indexOf("</w:pPr>", pPrMatch.index);
    if (closeIdx !== -1) {
      cleanXml = cleanXml.slice(0, closeIdx) + standardElements + cleanXml.slice(closeIdx);
    }
  } else {
    const selfClose = cleanXml.match(/<w:pPr\b[^>]*\/>/);
    if (selfClose && selfClose.index !== undefined) {
      cleanXml =
        cleanXml.slice(0, selfClose.index) +
        `<w:pPr>${standardElements}</w:pPr>` +
        cleanXml.slice(selfClose.index + selfClose[0].length);
    } else {
      const pOpen = cleanXml.match(SAFE_P_OPEN_REGEX);
      if (pOpen && pOpen.index !== undefined) {
        const ins = pOpen.index + pOpen[0].length;
        cleanXml = cleanXml.slice(0, ins) + `<w:pPr>${standardElements}</w:pPr>` + cleanXml.slice(ins);
      }
    }
  }
  return cleanXml;
}

export function insertingLeadingRun(run: string, xml: string): string | null {
  const m = xml.match(FIRST_PARAGRAPH_INSERT_REGEX);
  if (!m || m.index === undefined) return null;
  const prefixTag = m[0];
  if (prefixTag.endsWith("/>")) {
    const opened = `${prefixTag.slice(0, -2)}>`;
    return xml.slice(0, m.index) + `${opened}${run}</w:p>` + xml.slice(m.index + prefixTag.length);
  }
  const ins = m.index + prefixTag.length;
  return xml.slice(0, ins) + run + xml.slice(ins);
}

function stripQuestionLabel(xml: string): { xml: string; pointsText: string; detectedSep: string } {
  const matches = Array.from(xml.matchAll(T_TAG_CAPTURE_REGEX));
  if (matches.length === 0) return { xml, pointsText: "", detectedSep: "." };

  let fullText = "";
  const nodeSpans: Array<{ startIdx: number; endIdx: number; start: number; end: number; val: string }> = [];
  for (const m of matches) {
    if (m.index === undefined) continue;
    const whole = m[0];
    const openEnd = whole.indexOf(">") + 1;
    const valStart = m.index + openEnd;
    const valEnd = valStart + m[1].length;
    const rawVal = unescapeXml(m[1]);
    const start = fullText.length;
    fullText += rawVal;
    nodeSpans.push({ startIdx: valStart, endIdx: valEnd, start, end: fullText.length, val: rawVal });
  }

  const mLabel = fullText.match(QUESTION_STRIP_LABEL_REGEX);
  if (!mLabel) return { xml, pointsText: "", detectedSep: "." };

  const sep1 = mLabel[1] ?? mLabel[2] ?? "";
  let pointsText = "";
  if (mLabel[3]) {
    const pts = mLabel[3].trim();
    if (pts) pointsText = ` ${pts}`;
  }
  const sep2 = mLabel[4] ?? "";
  const allSep = sep1 + sep2;
  const detectedSep = allSep.includes(":") || allSep.includes("：") ? ":" : ".";

  const charsToRemove = mLabel[0].length;
  let newXml = xml;
  for (let i = nodeSpans.length - 1; i >= 0; i--) {
    const span = nodeSpans[i];
    if (span.end <= charsToRemove) {
      newXml = newXml.slice(0, span.startIdx) + newXml.slice(span.endIdx);
    } else if (span.start < charsToRemove && charsToRemove < span.end) {
      const sliceIdx = charsToRemove - span.start;
      const remVal = span.val.slice(sliceIdx);
      newXml = newXml.slice(0, span.startIdx) + escapeXml(remVal) + newXml.slice(span.endIdx);
    }
  }
  newXml = newXml.replace(EMPTY_TEXT_ONLY_RUN_REGEX, "");
  return { xml: newXml, pointsText, detectedSep };
}

export function replacingQuestionNumber(
  xml: string,
  number: number,
  profile: DocxLayoutProfile
): string {
  let cleanXml = stripLeadingTabsInStem(xml).replace(JC_TAG_REGEX, "");
  cleanXml = cleanStemParagraph(cleanXml, profile);

  const halfPts = Math.max(24, profile.fontSizePt * 2);
  const { xml: strippedXml, pointsText, detectedSep } = stripQuestionLabel(cleanXml);
  const boldLabel = `<w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/><w:b/><w:bCs/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr><w:t xml:space="preserve">Câu ${number}${pointsText}${detectedSep} </w:t></w:r>`;

  const inserted = insertingLeadingRun(boldLabel, strippedXml);
  if (inserted !== null) return inserted;
  return `<w:p>${boldLabel}</w:p>${strippedXml}`;
}

function stripChoiceLabel(xml: string, trueFalse: boolean): string {
  // The label ends before any formula or picture; the space after one is kept.
  const visualStart = xml.search(/<m:oMath|<w:drawing|<w:object|<w:pict/);
  const matches = Array.from(xml.matchAll(T_TAG_CAPTURE_REGEX)).filter(
    (m) => visualStart === -1 || (m.index ?? 0) < visualStart
  );
  if (matches.length === 0) return xml;

  let fullText = "";
  const nodeSpans: Array<{ startIdx: number; endIdx: number; start: number; end: number; val: string }> = [];
  for (const m of matches) {
    if (m.index === undefined) continue;
    const whole = m[0];
    const openEnd = whole.indexOf(">") + 1;
    const valStart = m.index + openEnd;
    const valEnd = valStart + m[1].length;
    const rawVal = unescapeXml(m[1]);
    const start = fullText.length;
    fullText += rawVal;
    nodeSpans.push({ startIdx: valStart, endIdx: valEnd, start, end: fullText.length, val: rawVal });
  }

  const labelRegex = trueFalse ? CHOICE_STRIP_TF_REGEX : CHOICE_STRIP_MC_REGEX;
  const mLabel = fullText.match(labelRegex);
  if (!mLabel) return xml;

  const charsToRemove = mLabel[0].length;
  let newXml = xml;
  for (let i = nodeSpans.length - 1; i >= 0; i--) {
    const span = nodeSpans[i];
    if (span.end <= charsToRemove) {
      newXml = newXml.slice(0, span.startIdx) + newXml.slice(span.endIdx);
    } else if (span.start < charsToRemove && charsToRemove < span.end) {
      const sliceIdx = charsToRemove - span.start;
      const remVal = span.val.slice(sliceIdx);
      newXml = newXml.slice(0, span.startIdx) + escapeXml(remVal) + newXml.slice(span.endIdx);
    }
  }
  return newXml.replace(EMPTY_TEXT_ONLY_RUN_REGEX, "");
}

export function replacingChoiceLabel(
  xml: string,
  label: string,
  trueFalse: boolean,
  fontHalfPoints = 24
): string {
  const halfPts = Math.max(24, fontHalfPoints);
  const suffix = trueFalse ? ")" : ".";
  const boldLabel = `<w:r><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:cs="Times New Roman"/><w:b/><w:bCs/><w:sz w:val="${halfPts}"/><w:szCs w:val="${halfPts}"/></w:rPr><w:t xml:space="preserve">${label}${suffix} </w:t></w:r>`;
  const stripped = stripChoiceLabel(xml, trueFalse);
  const inserted = insertingLeadingRun(boldLabel, stripped);
  if (inserted !== null) return inserted;
  return boldLabel + stripped;
}

export function cleanOptionRuns(runs: string): string {
  let r = runs;
  while (true) {
    const m = r.match(LEADING_WS_RUN_REGEX);
    if (!m || m[0].length === 0) break;
    if (!isWhitespaceOrTabOnlyFragment(m[0])) break;
    r = r.slice(m[0].length);
  }
  if (r.includes("<w:tab")) {
    r = r.replace(LEADING_TABS_IN_RUN_REGEX, "$1");
  }
  while (true) {
    const m = r.match(TRAILING_WS_RUN_REGEX);
    if (!m || m[0].length === 0) break;
    if (!isWhitespaceOrTabOnlyFragment(m[0])) break;
    r = r.slice(0, r.length - m[0].length);
  }
  if (r.includes("<w:tab")) {
    const runMatches = Array.from(r.matchAll(RUN_BLOCK_REGEX));
    const lastMatch = runMatches[runMatches.length - 1];
    if (lastMatch && lastMatch.index !== undefined) {
      const updatedLast = lastMatch[0].replace(TRAILING_TABS_IN_RUN_REGEX, "$1");
      if (updatedLast !== lastMatch[0]) {
        r = r.slice(0, lastMatch.index) + updatedLast + r.slice(lastMatch.index + lastMatch[0].length);
      }
    }
  }
  if (
    r.includes("<w:tab") &&
    !r.includes("<w:tbl") &&
    !r.includes("<w:txbxContent") &&
    !r.includes("<m:oMath")
  ) {
    r = r.replace(ANY_TAB_TAG_REGEX, '<w:t xml:space="preserve"> </w:t>');
  }
  r = r.replace(TRAILING_MULTI_SPACE_REGEX, " $2");
  return r;
}

export { detectPart, isPartInstruction, RUN_BLOCK_REGEX, T_TAG_CAPTURE_REGEX, PPR_BLOCK_REGEX, PPR_SELF_CLOSE_REGEX, SPACING_TAG_REGEX, KEEP_TAG_REGEX, TABS_BLOCK_REGEX, SAFE_P_OPEN_REGEX, TAB_RUN_STRIP_REGEX };
