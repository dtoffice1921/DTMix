import { DocxLayoutProfile, DocxPageFitMode } from "./types";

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
