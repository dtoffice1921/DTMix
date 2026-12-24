import { DocxLayoutProfile, DocxPageFitMode } from "./types";
import { visibleText } from "./xmlUtils";

export const STANDARD_13PT: DocxLayoutProfile = {
  fontSizePt: 13,
  lineSpacing240: 264,
  stemBeforeTwips: 60,
  stemAfterTwips: 40,
  optionBeforeTwips: 30,
  optionAfterTwips: 30,
  partHeaderBeforeTwips: 100,
  partHeaderAfterTwips: 40,
  marginTopTwips: 964,
  marginBottomTwips: 964,
  marginLeftTwips: 1020,
  marginRightTwips: 1020,
  headerTwips: 510,
  footerTwips: 510,
  overrideMargins: false,
  forceUniformFontSize: true,
};

export const COMPACT_13PT: DocxLayoutProfile = {
  fontSizePt: 13,
  lineSpacing240: 240,
  stemBeforeTwips: 20,
  stemAfterTwips: 10,
  optionBeforeTwips: 10,
  optionAfterTwips: 10,
  partHeaderBeforeTwips: 80,
  partHeaderAfterTwips: 20,
  marginTopTwips: 720,
  marginBottomTwips: 720,
  marginLeftTwips: 850,
  marginRightTwips: 850,
  headerTwips: 425,
  footerTwips: 425,
  overrideMargins: true,
  forceUniformFontSize: true,
};

export const BALANCED_12PT: DocxLayoutProfile = {
  fontSizePt: 12,
  lineSpacing240: 252,
  stemBeforeTwips: 40,
  stemAfterTwips: 20,
  optionBeforeTwips: 20,
  optionAfterTwips: 20,
  partHeaderBeforeTwips: 80,
  partHeaderAfterTwips: 30,
  marginTopTwips: 850,
  marginBottomTwips: 850,
  marginLeftTwips: 907,
  marginRightTwips: 907,
  headerTwips: 454,
  footerTwips: 454,
  overrideMargins: true,
  forceUniformFontSize: true,
};

export const COMPACT_12PT: DocxLayoutProfile = {
  fontSizePt: 12,
  lineSpacing240: 240,
  stemBeforeTwips: 0,
  stemAfterTwips: 10,
  optionBeforeTwips: 0,
  optionAfterTwips: 10,
  partHeaderBeforeTwips: 60,
  partHeaderAfterTwips: 20,
  marginTopTwips: 680,
  marginBottomTwips: 680,
  marginLeftTwips: 794,
  marginRightTwips: 794,
  headerTwips: 397,
  footerTwips: 397,
  overrideMargins: true,
  forceUniformFontSize: true,
};

export const PRESERVE_TEMPLATE_PROFILE: DocxLayoutProfile = {
  fontSizePt: 12,
  lineSpacing240: 240,
  stemBeforeTwips: 60,
  stemAfterTwips: 40,
  optionBeforeTwips: 40,
  optionAfterTwips: 40,
  partHeaderBeforeTwips: 0,
  partHeaderAfterTwips: 40,
  marginTopTwips: 1134,
  marginBottomTwips: 1134,
  marginLeftTwips: 1134,
  marginRightTwips: 1134,
  headerTwips: 709,
  footerTwips: 709,
  overrideMargins: false,
  forceUniformFontSize: false,
};

export const A4_FOUR_PAGE_CANDIDATES: DocxLayoutProfile[] = [
  STANDARD_13PT,
  COMPACT_13PT,
  BALANCED_12PT,
  COMPACT_12PT,
];

/** The same profile with less space between paragraphs, and a little wider if it was tight already. */
export function snugProfile(profile: DocxLayoutProfile): DocxLayoutProfile {
  const isTight = profile.stemBeforeTwips === 0;
  return {
    ...profile,
    stemBeforeTwips: isTight ? 0 : 20,
    stemAfterTwips: 0,
    optionBeforeTwips: 0,
    optionAfterTwips: isTight ? 0 : 10,
    partHeaderBeforeTwips: Math.min(profile.partHeaderBeforeTwips, 20),
    partHeaderAfterTwips: 0,
    marginLeftTwips: isTight ? Math.min(profile.marginLeftTwips, 680) : profile.marginLeftTwips,
    marginRightTwips: isTight ? Math.min(profile.marginRightTwips, 680) : profile.marginRightTwips,
    dropsBlankParagraphs: profile.forceUniformFontSize,
  };
}

export function intAttribute(name: string, tag: string): number | null {
  const needle = `${name}="`;
  let idx = tag.indexOf(needle);
  while (idx !== -1) {
    if (idx > 0) {
      const prev = tag[idx - 1];
      if (/[A-Za-z0-9_:-]/.test(prev)) {
        idx = tag.indexOf(needle, idx + 1);
        continue;
      }
    }
    const start = idx + needle.length;
    let end = start;
    while (end < tag.length && tag[end] >= "0" && tag[end] <= "9") {
      end++;
    }
    if (end > start) {
      return parseInt(tag.slice(start, end), 10);
    }
    return null;
  }
  return null;
}

export function stringAttribute(name: string, tag: string): string | null {
  const needle = `${name}="`;
  let idx = tag.indexOf(needle);
  while (idx !== -1) {
    if (idx > 0) {
      const prev = tag[idx - 1];
      if (/[A-Za-z0-9_:-]/.test(prev)) {
        idx = tag.indexOf(needle, idx + 1);
        continue;
      }
    }
    const start = idx + needle.length;
    const end = tag.indexOf('"', start);
    if (end !== -1) {
      return tag.slice(start, end);
    }
    return null;
  }
  return null;
}

export function defaultA4SectionXML(profile: DocxLayoutProfile): string {
  return `<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="${profile.marginTopTwips}" w:right="${profile.marginRightTwips}" w:bottom="${profile.marginBottomTwips}" w:left="${profile.marginLeftTwips}" w:header="${profile.headerTwips}" w:footer="${profile.footerTwips}" w:gutter="0"/></w:sectPr>`;
}

export function rightTextMargin(section: string): number {
  const pageSize = section.match(/<w:pgSz\b[^>]*\/>/)?.[0] ?? null;
  const pageMargins = section.match(/<w:pgMar\b[^>]*\/>/)?.[0] ?? null;
  const width = (pageSize ? intAttribute("w:w", pageSize) : null) ?? 11906;
  const left = (pageMargins ? intAttribute("w:left", pageMargins) : null) ?? 1020;
  const right = (pageMargins ? intAttribute("w:right", pageMargins) : null) ?? 1020;
  const gutter = (pageMargins ? intAttribute("w:gutter", pageMargins) : null) ?? 0;
  return Math.max(1000, width - left - right - gutter);
}

/** Width of the text a line can hold: the page between its margins, or one of its columns. */
export function columnTextWidth(section: string): number {
  const cols = section.match(/<w:cols\b[^>]*>/)?.[0] ?? "";
  const count = Math.max(1, (cols ? intAttribute("w:num", cols) : null) ?? 1);
  const space = (cols ? intAttribute("w:space", cols) : null) ?? 720;
  return Math.max(1000, Math.floor((rightTextMargin(section) - (count - 1) * space) / count));
}

export function adjustedSectionProperties(
  original: string,
  opts: {
    footerID: string;
    headerID?: string | null;
    startsAtOne: boolean;
    breakType?: "nextPage" | "oddPage" | null;
    profile: DocxLayoutProfile;
    fitMode: DocxPageFitMode;
  }
): string {
  const { footerID, headerID = null, startsAtOne, breakType = null, profile, fitMode } = opts;

  let sectPrAttrs = "";
  const sectOpenMatch = original.match(/<w:sectPr\b([^>]*)>/);
  if (sectOpenMatch && sectOpenMatch[1]) {
    sectPrAttrs = sectOpenMatch[1].trim();
  }
  const sectOpen = sectPrAttrs === "" ? "<w:sectPr>" : `<w:sectPr ${sectPrAttrs}>`;

  const headerRefs: string[] = Array.from(original.matchAll(/<w:headerReference\b[^>]*\/>/g)).map((m) => m[0]);
  if (headerID && !headerRefs.some((h) => h.includes('w:type="first"'))) {
    headerRefs.push(`<w:headerReference w:type="first" r:id="${headerID}"/>`);
  }

  const footerRefs: string[] = [
    `<w:footerReference w:type="first" r:id="${footerID}"/>`,
    `<w:footerReference w:type="default" r:id="${footerID}"/>`,
  ];
  if (original.includes('w:type="even"')) {
    footerRefs.push(`<w:footerReference w:type="even" r:id="${footerID}"/>`);
  }

  let typeTag = "";
  if (breakType) {
    typeTag = `<w:type w:val="${breakType}"/>`;
  } else {
    const typeMatch = original.match(/<w:type\b[^>]*\/>/);
    if (typeMatch) typeTag = typeMatch[0];
  }

  let pgSzTag = '<w:pgSz w:w="11906" w:h="16838"/>';
  if (fitMode === "preserveTemplate") {
    const pgSzMatch = original.match(/<w:pgSz\b[^>]*\/>/);
    if (pgSzMatch) pgSzTag = pgSzMatch[0];
  }

  const profileMarginTag = `<w:pgMar w:top="${profile.marginTopTwips}" w:right="${profile.marginRightTwips}" w:bottom="${profile.marginBottomTwips}" w:left="${profile.marginLeftTwips}" w:header="${profile.headerTwips}" w:footer="${profile.footerTwips}" w:gutter="0"/>`;
  let pgMarTag = profileMarginTag;
  const pgMarMatch = original.match(/<w:pgMar\b[^>]*\/>/);
  if (pgMarMatch) {
    const existingMar = pgMarMatch[0];
    if (fitMode === "preserveTemplate") {
      pgMarTag = existingMar;
    } else if (!profile.overrideMargins) {
      const top = intAttribute("w:top", existingMar) ?? profile.marginTopTwips;
      const bottom = intAttribute("w:bottom", existingMar) ?? profile.marginBottomTwips;
      const left = intAttribute("w:left", existingMar) ?? profile.marginLeftTwips;
      const right = intAttribute("w:right", existingMar) ?? profile.marginRightTwips;
      const gutter = intAttribute("w:gutter", existingMar) ?? 0;
      if (
        top >= 680 &&
        top <= 1134 &&
        bottom >= 680 &&
        bottom <= 1134 &&
        left >= 794 &&
        left <= 1134 &&
        right >= 794 &&
        right <= 1134 &&
        gutter === 0
      ) {
        pgMarTag = existingMar;
      }
    }
  }

  const pgBordersTag = original.match(/<w:pgBorders\b[^>]*>[\s\S]*?<\/w:pgBorders>/)?.[0] ?? "";

  let pgNumTypeTag = "";
  if (startsAtOne) {
    pgNumTypeTag = '<w:pgNumType w:fmt="decimal" w:start="1"/>';
  } else {
    const pgNumMatch = original.match(/<w:pgNumType\b[^>]*\/>/);
    if (pgNumMatch) pgNumTypeTag = pgNumMatch[0];
  }

  const colsTag = original.match(/<w:cols\b[^>]*\/>/)?.[0] ?? '<w:cols w:space="708"/>';
  const titlePgTag = headerID || original.includes("<w:titlePg") ? "<w:titlePg/>" : "";
  const docGridTag = original.match(/<w:docGrid\b[^>]*\/>/)?.[0] ?? '<w:docGrid w:linePitch="360"/>';

  const elements: string[] = [
    ...headerRefs,
    ...footerRefs,
    ...(typeTag ? [typeTag] : []),
    pgSzTag,
    pgMarTag,
    ...(pgBordersTag ? [pgBordersTag] : []),
    ...(pgNumTypeTag ? [pgNumTypeTag] : []),
    colsTag,
    ...(titlePgTag ? [titlePgTag] : []),
    docGridTag,
  ];
  return `${sectOpen}${elements.join("")}</w:sectPr>`;
}

/**
 * The paragraph that carries a section's properties. It is kept 1pt high so
 * that it does not spill onto a page of its own when the exam fills its last one.
 */
export function sectionEndParagraph(sectPr: string): string {
  return `<w:p><w:pPr><w:spacing w:before="0" w:after="0" w:line="20" w:lineRule="exact"/>${sectPr}</w:pPr></w:p>`;
}

/**
 * Closes one exam of the combined file. Exams start on an odd page, so that in
 * two-sided printing a code never begins on the back of the previous one, even
 * when Word paginates differently from countExamPages.
 */
export function sectionBreak(
  original: string,
  footerID: string,
  headerID: string | null,
  profile: DocxLayoutProfile,
  fitMode: DocxPageFitMode
): string {
  const properties = adjustedSectionProperties(original, {
    footerID,
    headerID,
    startsAtOne: true,
    breakType: "oddPage",
    profile,
    fitMode,
  });
  return sectionEndParagraph(properties);
}

/**
 * A section holding one empty page, placed after an exam with an odd number of
 * pages. Being a section of its own keeps it out of the exam's "Trang X/Y", and
 * it continues the page numbering so the next exam still falls on an odd page.
 * `blankRefs` are references to an empty header and footer: without them the
 * page would inherit those of the exam before it.
 */
export function blankPageSection(examSection: string, blankRefs = ""): string {
  const pgSz = examSection.match(/<w:pgSz\b[^>]*\/>/)?.[0] ?? "";
  const pgMar = examSection.match(/<w:pgMar\b[^>]*\/>/)?.[0] ?? "";
  return sectionEndParagraph(
    `<w:sectPr>${blankRefs}<w:type w:val="nextPage"/>${pgSz}${pgMar}</w:sectPr>`
  );
}

const EXTENT_CY_REGEX = /<wp:extent\b[^>]*\bcy="(\d+)"/g;
const STYLE_HEIGHT_PT_REGEX = /height\s*:\s*([0-9]+(?:\.[0-9]+)?)\s*pt/gi;
const TR_BLOCK_REGEX = /<w:tr\b[^>]*>[\s\S]*?<\/w:tr>/g;
const TC_BLOCK_REGEX = /<w:tc\b[^>]*>[\s\S]*?<\/w:tc>/g;
const P_BLOCK_REGEX = /<w:p\b[^>]*>[\s\S]*?<\/w:p>|<w:p\b[^>]*\/>/g;
const XML_TOKEN_SIMPLE_REGEX = /<\/?([A-Za-z_][A-Za-z0-9_.:-]*)(?:\s[^<>]*?)?\/?>/g;

export function extractRawTopLevelBlocks(xml: string): string[] {
  XML_TOKEN_SIMPLE_REGEX.lastIndex = 0;
  const stack: string[] = [];
  let blockStart: number | null = null;
  const blocks: string[] = [];
  let m: RegExpExecArray | null;
  while ((m = XML_TOKEN_SIMPLE_REGEX.exec(xml)) !== null) {
    const token = m[0];
    const name = m[1];
    if (token.startsWith("</")) {
      if (stack.length > 0) stack.pop();
      if (stack.length === 0 && blockStart !== null) {
        blocks.push(xml.slice(blockStart, m.index + token.length));
        blockStart = null;
      }
    } else if (token.endsWith("/>")) {
      if (stack.length === 0) {
        if (blockStart !== null) {
          blocks.push(xml.slice(blockStart, m.index));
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
    blocks.push(xml.slice(blockStart));
  }
  return blocks;
}

export function estimateA4PageCount(
  xml: string,
  sectionXML: string,
  profile: DocxLayoutProfile
): number {
  const pgSz = sectionXML.match(/<w:pgSz\b[^>]*\/>/)?.[0] ?? null;
  const pgMar = sectionXML.match(/<w:pgMar\b[^>]*\/>/)?.[0] ?? null;
  const pageWidthTwips = (pgSz ? intAttribute("w:w", pgSz) : null) ?? 11906;
  const pageHeightTwips = (pgSz ? intAttribute("w:h", pgSz) : null) ?? 16838;
  const topTwips = (pgMar ? intAttribute("w:top", pgMar) : null) ?? profile.marginTopTwips;
  const bottomTwips = (pgMar ? intAttribute("w:bottom", pgMar) : null) ?? profile.marginBottomTwips;
  const leftTwips = (pgMar ? intAttribute("w:left", pgMar) : null) ?? profile.marginLeftTwips;
  const rightTwips = (pgMar ? intAttribute("w:right", pgMar) : null) ?? profile.marginRightTwips;
  const gutterTwips = (pgMar ? intAttribute("w:gutter", pgMar) : null) ?? 0;

  const contentWidthPt = Math.max(300.0, (pageWidthTwips - leftTwips - rightTwips - gutterTwips) / 20.0);
  const contentHeightPt = Math.max(500.0, (pageHeightTwips - topTwips - bottomTwips) / 20.0);
  const fontSizePt = Math.max(12, profile.fontSizePt);
  const defaultLineScale = Math.max(240, profile.lineSpacing240) / 240.0;
  const defaultLineHeightPt = fontSizePt * 1.15 * defaultLineScale;
  const avgCharWidthPt = fontSizePt * 0.48;

  const visualExtraHeightPt = (fragment: string): number => {
    let extraPt = 0;
    if (fragment.includes("<wp:extent")) {
      EXTENT_CY_REGEX.lastIndex = 0;
      let m: RegExpExecArray | null;
      while ((m = EXTENT_CY_REGEX.exec(fragment)) !== null) {
        const emu = parseFloat(m[1]);
        if (!Number.isNaN(emu)) {
          extraPt = Math.max(extraPt, Math.min(contentHeightPt * 0.65, emu / 12700.0));
        }
      }
    }
    if (fragment.includes("height")) {
      STYLE_HEIGHT_PT_REGEX.lastIndex = 0;
      let m: RegExpExecArray | null;
      while ((m = STYLE_HEIGHT_PT_REGEX.exec(fragment)) !== null) {
        const pt = parseFloat(m[1]);
        if (!Number.isNaN(pt)) {
          extraPt += Math.min(contentHeightPt * 0.65, pt);
        }
      }
    }
    const mathCount = Math.max(0, fragment.split("<m:oMath").length - 1);
    if (mathCount > 0) extraPt += mathCount * 3.0;
    return extraPt;
  };

  const paragraphHeightPt = (pXML: string, availableWidthPt: number): number => {
    let beforePt = 0;
    let afterPt = 0;
    let lineHeight = defaultLineHeightPt;
    let indentPt = 0;

    if (pXML.includes("<w:spacing")) {
      const sp = pXML.match(/<w:spacing\b[^>]*\/>/)?.[0];
      if (sp) {
        const b = intAttribute("w:before", sp);
        const a = intAttribute("w:after", sp);
        const l = intAttribute("w:line", sp);
        if (b !== null) beforePt = b / 20.0;
        if (a !== null) afterPt = a / 20.0;
        if (l !== null) {
          lineHeight = Math.max(fontSizePt * 1.15, (fontSizePt * 1.15 * Math.max(240, l)) / 240.0);
        }
      }
    }
    if (pXML.includes("<w:ind")) {
      const ind = pXML.match(/<w:ind\b[^>]*\/>/)?.[0];
      if (ind) {
        indentPt += (intAttribute("w:left", ind) ?? 0) / 20.0;
        indentPt += (intAttribute("w:right", ind) ?? 0) / 20.0;
      }
    }

    const effectiveWidthPt = Math.max(80.0, availableWidthPt - indentPt);
    const charsPerLine = Math.max(12.0, Math.floor(effectiveWidthPt / avgCharWidthPt));
    const tabCount = pXML.includes("<w:tab") ? Math.max(0, pXML.split("<w:tab/>").length - 1) : 0;
    const explicitBreaks = pXML.includes("<w:br") ? Math.max(0, pXML.split("<w:br/>").length - 1) : 0;
    const hasVisual = pXML.includes("<w:drawing") || pXML.includes("<w:pict");
    const rawText = visibleText(pXML).trim();

    let lines = 1.0;
    if (rawText.length > 0) {
      const factor = tabCount >= 2 ? 1.08 : 1.0;
      const chars = rawText.length * factor;
      lines = Math.max(1.0, Math.ceil(chars / charsPerLine)) + explicitBreaks;
    } else if (explicitBreaks > 0) {
      lines = 1 + explicitBreaks;
    }
    let total = beforePt + afterPt + lines * lineHeight;
    if (hasVisual || pXML.includes("<m:oMath")) {
      total = Math.max(total, beforePt + afterPt + lineHeight + visualExtraHeightPt(pXML));
    }
    if (pXML.includes("<w:keepNext")) {
      total += 4.0;
    }
    return total;
  };

  const tableHeightPt = (tblXML: string): number => {
    let totalTableHeight = 6.0;
    const rows = tblXML.match(TR_BLOCK_REGEX) ?? [];
    for (const rowXML of rows) {
      const cells = rowXML.match(TC_BLOCK_REGEX) ?? [];
      const colCount = Math.max(1, cells.length);
      let maxCellHeight = defaultLineHeightPt + 6.0;
      for (const cellXML of cells) {
        const tcWTag = cellXML.match(/<w:tcW\b[^>]*\bw:w="\d+"/)?.[0];
        const cellWidthPt = tcWTag
          ? Math.max(60.0, (intAttribute("w:w", tcWTag) ?? 2000) / 20.0)
          : contentWidthPt / colCount;
        let cellHeight = 4.0;
        const ps = cellXML.match(P_BLOCK_REGEX) ?? [];
        for (const p of ps) {
          cellHeight += paragraphHeightPt(p, cellWidthPt - 8.0);
        }
        maxCellHeight = Math.max(maxCellHeight, cellHeight);
      }
      totalTableHeight += maxCellHeight;
    }
    return totalTableHeight;
  };

  let accumulatedPt = 0.0;
  for (const block of extractRawTopLevelBlocks(xml)) {
    if (block.startsWith("<w:tbl")) {
      accumulatedPt += tableHeightPt(block);
    } else if (block.startsWith("<w:p")) {
      accumulatedPt += paragraphHeightPt(block, contentWidthPt);
    }
  }
  return Math.max(1, Math.ceil(accumulatedPt / contentHeightPt));
}
