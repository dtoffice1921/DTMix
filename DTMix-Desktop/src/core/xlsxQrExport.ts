import JSZip from "jszip";
import QRCode from "qrcode";
import { encodeMonochromePNG } from "./pngEncoder";
import { utf8ByteLength } from "./platform";
import { MixedQuestion, MixedVariant } from "./types";
import { escapeXml, samePart, uniquePreservingOrder } from "./xmlUtils";

const UPPERCASE_LABELS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".split("");
const LOWERCASE_LABELS = "abcdefghijklmnopqrstuvwxyz".split("");

export function labelAt(index: number, trueFalse: boolean): string {
  const pool = trueFalse ? LOWERCASE_LABELS : UPPERCASE_LABELS;
  return index >= 0 && index < pool.length ? pool[index] : String(index + 1);
}

export function makeTNMakerAnswerString(variant: MixedVariant): string {
  const p1Questions = variant.questions
    .filter((q) => q.type === "multipleChoice")
    .sort((a, b) => a.number - b.number);
  const p1Answers = p1Questions
    .map((q) => {
      const trimmed = q.answerText.trim().toUpperCase();
      const first = trimmed[0] ?? "";
      return first >= "A" && first <= "D" ? first : "?";
    })
    .join("");

  const p2Questions = variant.questions
    .filter((q) => q.type === "trueFalse")
    .sort((a, b) => a.number - b.number);
  const p2Answers = p2Questions
    .map((q) => {
      const trueLabels = new Set(
        q.answerText
          .trim()
          .toLowerCase()
          .split(",")
          .map((s) => s.trim())
          .filter(Boolean)
      );
      const count = q.assertions.length === 0 ? 4 : q.assertions.length;
      let res = "";
      for (let i = 0; i < count; i++) {
        res += trueLabels.has(labelAt(i, true)) ? "Đ" : "S";
      }
      return res;
    })
    .join("_");

  const p3Questions = variant.questions
    .filter((q) => q.type === "shortAnswer")
    .sort((a, b) => a.number - b.number);
  const p3Answers = p3Questions.map((q) => q.answerText.trim()).join("_");

  const segments: string[] = [];
  if (p1Answers || p2Answers || p3Answers) {
    segments.push(p1Answers);
    if (p2Answers || p3Answers) {
      segments.push(p2Answers);
      if (p3Answers) {
        segments.push(p3Answers);
      }
    }
  }
  return segments.join("#");
}

function tnMakerVariantEntry(variant: MixedVariant): string {
  const codeKey = variant.code < 1000 ? String(variant.code).padStart(3, "0") : String(variant.code);
  const answerString = makeTNMakerAnswerString(variant);
  const escaped = answerString.replace(/\\/g, "\\\\").replace(/"/g, '\\"');
  return `"${codeKey}":"${escaped}"`;
}

export function buildTNMakerJSON(variants: MixedVariant[]): string {
  const parts = ['"success":true', '"type":5', ...variants.map(tnMakerVariantEntry)];
  return `{${parts.join(",")}}`;
}

/** Renders a QR code (error correction M) as a black-on-white PNG. */
export function renderQRCodePNG(text: string, opts: { scale: number; margin: number }): Uint8Array {
  const qr = QRCode.create(text, { errorCorrectionLevel: "M" });
  const size = qr.modules.size;
  const { scale, margin } = opts;
  const dim = (size + margin * 2) * scale;
  return encodeMonochromePNG(dim, dim, (x, y) => {
    const col = Math.floor(x / scale) - margin;
    const row = Math.floor(y / scale) - margin;
    if (col < 0 || row < 0 || col >= size || row >= size) return false;
    return Boolean(qr.modules.get(row, col));
  });
}

export async function generateTNMakerQRCodes(
  variants: MixedVariant[]
): Promise<Array<{ fileName: string; legacyName: string; data: Uint8Array }>> {
  const chunks: MixedVariant[][] = [];
  let currentChunk: MixedVariant[] = [];
  const baseHeaderBytes = utf8ByteLength('{"success":true,"type":5}');
  let currentBytes = baseHeaderBytes;
  const maxQRPayloadBytes = 2200;

  for (const variant of variants) {
    const entryBytes = utf8ByteLength(tnMakerVariantEntry(variant)) + 1;
    if (
      currentChunk.length === 0 ||
      (currentChunk.length < 24 && currentBytes + entryBytes <= maxQRPayloadBytes)
    ) {
      currentChunk.push(variant);
      currentBytes += entryBytes;
    } else {
      chunks.push(currentChunk);
      currentChunk = [variant];
      currentBytes = baseHeaderBytes + entryBytes;
    }
  }
  if (currentChunk.length > 0) {
    chunks.push(currentChunk);
  }

  const outputs: Array<{ fileName: string; legacyName: string; data: Uint8Array }> = [];
  for (let index = 0; index < chunks.length; index++) {
    const json = buildTNMakerJSON(chunks[index]);
    const pngBuffer = renderQRCodePNG(json, { scale: 10, margin: 2 });
    const fileName = chunks.length === 1 ? "QRCode_TNMaker.png" : `QRCode_TNMaker_${index + 1}.png`;
    const legacyName = `QrCode${index + 1}.png`;
    outputs.push({ fileName, legacyName, data: pngBuffer });
  }
  return outputs;
}

function excelColumnName(num: number): string {
  let value = num;
  let name = "";
  while (value > 0) {
    const remainder = (value - 1) % 26;
    name = String.fromCharCode(65 + remainder) + name;
    value = Math.floor((value - 1) / 26);
  }
  return name;
}

function answerValue(question: MixedQuestion): string {
  const answer = question.answerText.trim();
  if (!answer) return "";
  switch (question.type) {
    case "multipleChoice":
      return answer.toUpperCase();
    case "trueFalse": {
      const trueLabels = new Set(
        answer
          .split(",")
          .map((s) => s.trim().toLowerCase())
          .filter(Boolean)
      );
      let res = "";
      for (let i = 0; i < question.assertions.length; i++) {
        res += trueLabels.has(labelAt(i, true)) ? "Đ" : "S";
      }
      return res;
    }
    case "shortAnswer":
      return answer;
    case "essay":
      return "";
  }
}

function answerRowXML(row: number, values: string[], header = false): string {
  const cells = values
    .map((value, index) => {
      const ref = `${excelColumnName(index + 1)}${row}`;
      const style = header ? ' s="1"' : "";
      return `<c r="${ref}" t="inlineStr"${style}><is><t xml:space="preserve">${escapeXml(value)}</t></is></c>`;
    })
    .join("");
  return `<row r="${row}">${cells}</row>`;
}

function answerWorksheetXML(variants: MixedVariant[], rows: MixedQuestion[]): string {
  const xmlRows: string[] = [];
  const header = ["Phần", "Câu\\Mã Đề", ...variants.map((v) => String(v.code))];
  xmlRows.push(answerRowXML(1, header, true));
  rows.forEach((row, index) => {
    const answers = variants.map((variant) => {
      const found = variant.questions.find(
        (q) => samePart(q.part, row.part) && q.number === row.number
      );
      return found ? answerValue(found) : "";
    });
    xmlRows.push(answerRowXML(index + 2, [row.part, String(row.number), ...answers]));
  });
  const finalColumn = excelColumnName(variants.length + 2);
  const lastRow = Math.max(rows.length + 1, 1);
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><dimension ref="A1:${finalColumn}${lastRow}"/><sheetViews><sheetView showGridLines="1" workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight="18"/><cols><col min="1" max="1" width="12" customWidth="1"/><col min="2" max="2" width="14" customWidth="1"/><col min="3" max="${variants.length + 2}" width="12" customWidth="1"/></cols><sheetData>${xmlRows.join("")}</sheetData><autoFilter ref="A1:${finalColumn}${lastRow}"/><pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/></worksheet>`;
}

const ANSWER_CONTENT_TYPES =
  '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>';
const ANSWER_ROOT_RELS =
  '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>';
const ANSWER_WORKBOOK =
  '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><bookViews><workbookView activeTab="0"/></bookViews><sheets><sheet name="Đáp án" sheetId="1" r:id="rId1"/></sheets><calcPr calcMode="auto"/></workbook>';
const ANSWER_WORKBOOK_RELS =
  '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>';
const ANSWER_STYLES =
  '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Arial"/><family val="2"/></font><font><b/><sz val="11"/><name val="Arial"/><family val="2"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';

export async function exportAnswerXLSXBuffer(variants: MixedVariant[]): Promise<Uint8Array> {
  const firstVariant = variants[0];
  if (!firstVariant) {
    throw new Error("Chưa có mã đề để xuất đáp án.");
  }
  const orderedParts = uniquePreservingOrder(firstVariant.questions.map((q) => q.part));
  const questionRows = orderedParts.flatMap((part) =>
    firstVariant.questions.filter((q) => samePart(q.part, part)).sort((a, b) => a.number - b.number)
  );
  const sheet = answerWorksheetXML(variants, questionRows);

  const zip = new JSZip();
  zip.file("[Content_Types].xml", ANSWER_CONTENT_TYPES);
  zip.file("_rels/.rels", ANSWER_ROOT_RELS);
  zip.file("xl/workbook.xml", ANSWER_WORKBOOK);
  zip.file("xl/_rels/workbook.xml.rels", ANSWER_WORKBOOK_RELS);
  zip.file("xl/styles.xml", ANSWER_STYLES);
  zip.file("xl/worksheets/sheet1.xml", sheet);
  return zip.generateAsync({ type: "uint8array", compression: "DEFLATE" });
}
