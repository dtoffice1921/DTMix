import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import JSZip from "jszip";
import jsQR from "jsqr";
import { PNG } from "pngjs";
import sax from "sax";
import { makeVariants, partRank } from "../core/mixingEngine";
import { STANDARD_13PT } from "../core/layoutProfiles";
import { buildExportPackage, defaultExamInfo } from "../core/mixerExportService";
import { countExamPages } from "../core/pageCounter";
import { exportPackageWithReport, exportTemplateDocxWithReport } from "./nodeFileExport";
import {
  getDraftWarning,
  type ImportedQuestionDraft,
  type ReleaseAsset,
} from "../core/types";
import {
  checkForUpdates,
  compareSemVer,
  isNewerVersion,
  selectBestAssetForPlatform,
} from "../core/updateService";
import {
  hasMultipleQuestions,
  parseDocxBuffer,
  splitIfMultiple,
} from "../core/wordImportService";
import {
  buildTNMakerJSON,
  exportAnswerXLSXBuffer,
  generateTNMakerQRCodes,
  makeTNMakerAnswerString,
  renderQRCodePNG,
} from "../core/xlsxQrExport";
import { topLevelXMLBlocks, visibleText } from "../core/xmlUtils";

function decodeQRCodePNG(png: Uint8Array): string | null {
  const image = PNG.sync.read(Buffer.from(png));
  const decoded = jsQR(new Uint8ClampedArray(image.data), image.width, image.height);
  return decoded ? decoded.data : null;
}

test("QR PNG encoder produces scannable codes with the exact TNMaker payload", () => {
  const payloads = [
    "DTMix",
    '{"success":true,"type":5,"101":"ABCD#ĐSĐS_SSĐĐ#12,5"}',
    `{"success":true,"type":5,${Array.from({ length: 24 }, (_, i) => `"${101 + i}":"${"ABCD".repeat(10)}#ĐSĐS_ĐĐSS#1,5_22"`).join(",")}}`,
  ];
  for (const text of payloads) {
    assert.equal(decodeQRCodePNG(renderQRCodePNG(text, { scale: 10, margin: 2 })), text);
  }
});

async function buildDocxBufferFromBodyXML(bodyInnerXml: string): Promise<Buffer> {
  const docXML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
            xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math">
  <w:body>
    ${bodyInnerXml}
    <w:sectPr>
      <w:pgSz w:w="11906" w:h="16838"/>
      <w:pgMar w:top="850" w:right="850" w:bottom="850" w:left="1134" w:header="450" w:footer="450" w:gutter="0"/>
    </w:sectPr>
  </w:body>
</w:document>`;

  const zip = new JSZip();
  zip.file(
    "[Content_Types].xml",
    `<?xml version="1.0" encoding="UTF-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-officedocument.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>`
  );
  zip.file(
    "_rels/.rels",
    `<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>`
  );
  zip.file("word/document.xml", docXML);
  zip.file(
    "word/_rels/document.xml.rels",
    `<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"></Relationships>`
  );
  return zip.generateAsync({ type: "nodebuffer", compression: "DEFLATE" });
}

function p(runsXml: string, extraPpr = ""): string {
  const ppr = extraPpr ? `<w:pPr>${extraPpr}</w:pPr>` : "";
  return `<w:p>${ppr}${runsXml}</w:p>`;
}

function r(text: string, opts?: { bold?: boolean; underline?: boolean; red?: boolean }): string {
  const rprParts: string[] = [];
  if (opts?.bold) rprParts.push("<w:b/>");
  if (opts?.underline) rprParts.push('<w:u w:val="single"/>');
  if (opts?.red) rprParts.push('<w:color w:val="FF0000"/>');
  const rpr = rprParts.length > 0 ? `<w:rPr>${rprParts.join("")}</w:rPr>` : "";
  const escaped = text
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
  return `<w:r>${rpr}<w:t xml:space="preserve">${escaped}</w:t></w:r>`;
}

function assertValidXml(xmlString: string): void {
  const parser = sax.parser(true);
  let parseError: Error | null = null;
  parser.onerror = (err) => {
    parseError = err;
  };
  parser.write(xmlString).close();
  assert.equal(parseError, null, `Invalid XML: ${parseError ? String(parseError) : ""}`);
}

function buildSampleExamBodyXML(): string {
  return [
    p(r("TRƯỜNG THPT PHÚ TÂN", { bold: true })),
    p(r("TỔ VẬT LÍ - CÔNG NGHỆ")),
    p(r("ĐỀ KIỂM TRA GIỮA KỲ I NĂM HỌC 2026 - 2027")),
    p(r("MÔN: Vật lí 12   THỜI GIAN: 45 PHÚT")),
    p(r("Mã đề: 101")),
    p(r("PHẦN I. Câu trắc nghiệm nhiều phương án lựa chọn.", { bold: true })),
    p(r("Câu 1: Đơn vị của tần số dao động điều hòa là gì?")),
    p(r("A. Mét (m)   ") + r("B.", { underline: true }) + r(" Hertz (Hz)   C. Giây (s)   D. Radian (rad)")),
    p(r("Câu 2: Trong công thức v = ±ω√(A² − x²), đại lượng ω là:")),
    p(
      `${r("A.", { red: true })} ${r("Tần số góc.")}` +
        `</w:p><w:p>${r("B. Chu kỳ dao động.")}` +
        `</w:p><w:p>${r("C. Biên độ.")}` +
        `</w:p><w:p>${r("D. Pha ban đầu.")}`.replace(/<\/w:p><w:p>/g, "")
    ),
    p(r("Câu 3: Biểu thức công thức ") + '<m:oMath><m:r><m:t>E=mc^2</m:t></m:r></m:oMath>'),
    p(r("A. E = m + c   B. ") + r("C. E = mc²", { underline: true }) + r("   D. E = m/c")),
    p(r("B. ") + r("E = mc", { red: true })),
  ].join("");
}

test("WordImportService parses Phần I, II, III, IV with underline/red keys and metadata", async () => {
  const body = [
    p(r("TRƯỜNG THCS VÀ THPT PHÚ TÂN")),
    p(r("TỔ LÝ - TIN")),
    p(r("ĐỀ KIỂM TRA HỌC KỲ I NĂM HỌC 2026 - 2027")),
    p(r("MÔN: Vật lí 12 THỜI GIAN LÀM BÀI: 50 PHÚT")),
    p(r("PHẦN I. Câu trắc nghiệm nhiều phương án lựa chọn.")),
    p(r("Câu 1: Vận tốc truyền sóng phụ thuộc vào yếu tố nào?")),
    p(r("A. Tần số   ") + r("B. Bản chất môi trường", { underline: true }) + r("   C. Biên độ   D. Năng lượng")),
    p(r("Câu 2: Ký hiệu góc pha là α = 30°.")),
    p(r("A. Sai số   B. Độ lệch   C. Pha   ") + r("D. 30°", { red: true })),
    p(r("PHẦN II. Câu trắc nghiệm đúng sai.")),
    p(r("Câu 3: Xét chuyển động tròn đều:")),
    p(r("a)", { underline: true }) + r(" Tốc độ dài không đổi.")),
    p(r("b) Vectơ vận tốc không đổi.")),
    p(r("c)", { red: true }) + r(" Gia tốc hướng tâm luôn hướng vào tâm.")),
    p(r("d) Độ lớn gia tốc bằng không.")),
    p(r("PHẦN III. Câu trắc nghiệm trả lời ngắn.")),
    p(r("Câu 4: Tính chu kỳ dao động với f = 2 Hz (giây).")),
    p(r("Đáp án: 0,5")),
    p(r("B. TỰ LUẬN")),
    p(r("Câu 5: Trình bày định luật bảo toàn cơ năng.")),
  ].join("");

  const docxBuf = await buildDocxBufferFromBodyXML(body);
  const result = await parseDocxBuffer(docxBuf, "VatLy_K12_GK1.docx");

  assert.equal(result.info.school, "TRƯỜNG THCS VÀ THPT PHÚ TÂN");
  assert.equal(result.info.group, "TỔ LÝ - TIN");
  assert.equal(result.info.durationMinutes, "50");
  assert.equal(result.info.academicYear, "2026 - 2027");
  assert.equal(result.info.grade, "12");

  assert.equal(result.drafts.length, 5);
  const [q1, q2, q3, q4, q5] = result.drafts;

  assert.equal(q1.part, "Phần I");
  assert.equal(q1.type, "multipleChoice");
  assert.equal(q1.options.length, 4);
  assert.equal(q1.answerText, "B");

  assert.equal(q2.part, "Phần I");
  assert.equal(q2.answerText, "D");

  assert.equal(q3.part, "Phần II");
  assert.equal(q3.type, "trueFalse");
  assert.equal(q3.assertions.length, 4);
  assert.equal(q3.answerText, "a, c");

  assert.equal(q4.part, "Phần III");
  assert.equal(q4.type, "shortAnswer");
  assert.equal(q4.answerText, "0,5");

  assert.equal(q5.part, "Phần IV");
  assert.equal(q5.type, "essay");
  assert.equal(getDraftWarning(q1), null);
  assert.equal(getDraftWarning(q3), null);
  assert.equal(getDraftWarning(q4), null);
  assert.equal(getDraftWarning(q5), null);
});

test("WordImportService ignores short red/underlined words in Phần II unless marker prefix", async () => {
  const body = [
    p(r("PHẦN II. Đúng sai")),
    p(r("Câu 1: Nhận định nào đúng?")),
    p(r("a) Áp suất khí ") + r("tăng", { underline: true }) + r(" khi nén đẳng nhiệt.")),
    p(r("b)", { underline: true }) + r(" Thể tích giảm tỉ lệ nghịch áp suất.")),
  ].join("");

  const docxBuf = await buildDocxBufferFromBodyXML(body);
  const result = await parseDocxBuffer(docxBuf, "test_tf_trap.docx");
  assert.equal(result.drafts.length, 1);
  // a) only had word "tăng" underlined (not prefix a)), so only b) prefix WAS underlined
  assert.equal(result.drafts[0].answerText, "b");
});

test("hasMultipleQuestions and splitIfMultiple cleanly split two stuck questions", () => {
  const stuck: ImportedQuestionDraft = {
    id: "q-stuck",
    number: 1,
    part: "Phần I",
    type: "multipleChoice",
    stem: "Nội dung câu 1\nA. 1   B. 2   C. 3   D. 4.\nCâu 2: Nội dung câu 2",
    options: ["A. Đáp án 2A", "B. Đáp án 2B", "C. Đáp án 2C", "D. Đáp án 2D"],
    assertions: [],
    answerText: "A",
    mediaFileNames: [],
    sourcePart: "Phần I",
    sourceOrderInPart: 0,
    hasContentEdits: false,
    hasStemEdits: false,
  };

  assert.equal(hasMultipleQuestions(stuck), true);
  const pair = splitIfMultiple(stuck);
  assert.ok(pair);
  assert.equal(pair[0].number, 1);
  assert.equal(pair[0].stem, "Nội dung câu 1");
  assert.equal(pair[0].options.length, 4);
  assert.equal(pair[1].number, 2);
  assert.equal(pair[1].stem, "Nội dung câu 2");
  assert.equal(pair[1].options.length, 4);
});

test("MixingEngine maintains permutation and answer-key invariants across rules", () => {
  const drafts: ImportedQuestionDraft[] = [
    {
      id: "d1",
      number: 1,
      part: "Phần I",
      type: "multipleChoice",
      stem: "Câu hỏi 1",
      options: ["A. x", "B. x", "C. y", "D. z"], // duplicate content B matches A
      assertions: [],
      answerText: "B",
      mediaFileNames: [],
      sourcePart: "Phần I",
      sourceOrderInPart: 0,
      hasContentEdits: false,
      hasStemEdits: false,
    },
    {
      id: "d2",
      number: 2,
      part: "Phần I",
      type: "multipleChoice",
      stem: "Câu hỏi 2",
      options: ["A. Một", "B. Hai", "C. Ba", "D. Bốn"],
      assertions: [],
      answerText: "C",
      mediaFileNames: [],
      sourcePart: "Phần I",
      sourceOrderInPart: 1,
      hasContentEdits: false,
      hasStemEdits: false,
    },
    {
      id: "d3",
      number: 3,
      part: "Phần II",
      type: "trueFalse",
      stem: "Câu đúng sai 3",
      options: [],
      assertions: ["a) Ý 0", "b) Ý 1", "c) Ý 2", "d) Ý 3"],
      answerText: "a, d",
      mediaFileNames: [],
      sourcePart: "Phần II",
      sourceOrderInPart: 0,
      hasContentEdits: false,
      hasStemEdits: false,
    },
    {
      id: "d4",
      number: 4,
      part: "Phần III",
      type: "shortAnswer",
      stem: "Câu trả lời ngắn 4",
      options: [],
      assertions: [],
      answerText: "12,5",
      mediaFileNames: [],
      sourcePart: "Phần III",
      sourceOrderInPart: 0,
      hasContentEdits: false,
      hasStemEdits: false,
    },
  ];

  const variants = makeVariants(drafts, 1201, 6, true, {
    "Phần I": 3,
    "Phần II": 3,
    "Phần III": 0,
  });

  assert.equal(variants.length, 6);
  assert.deepEqual(
    variants.map((v) => v.code),
    [1201, 1202, 1203, 1204, 1205, 1206]
  );

  for (const v of variants) {
    assert.equal(v.questions.length, 4);
    // Part order maintained: Phần I before Phần II before Phần III
    const ranks = v.questions.map((q) => partRank(q.part));
    assert.deepEqual(ranks, [...ranks].sort((a, b) => a - b));

    // Question numbering resets 1..N per part (Vietnamese GDPT 2018 layout)
    assert.deepEqual(
      v.questions.map((q) => q.number),
      [1, 2, 1, 1]
    );

    const mc1 = v.questions.find((q) => q.sourceDraftID === "d1")!;
    const origIdx1 = mc1.sourceOptionIndices.indexOf(1); // B was index 1
    assert.equal(mc1.answerText, String.fromCharCode(65 + origIdx1));

    const tf3 = v.questions.find((q) => q.sourceDraftID === "d3")!;
    const origTrueSet = new Set([0, 3]); // a and d
    const expectedTF = tf3.sourceAssertionIndices
      .map((srcIdx, newIdx) => (origTrueSet.has(srcIdx) ? String.fromCharCode(97 + newIdx) : null))
      .filter((x): x is string => x !== null)
      .join(", ");
    assert.equal(tf3.answerText, expectedTF);
  }
});

test("Export pipeline outputs valid template DOCX, XLSX answers, TNMaker PNG QR codes, and ZIP package", async () => {
  const tmpDir = await fs.promises.mkdtemp(path.join(os.tmpdir(), "dtmix-test-"));
  try {
    const templateBody = [
      p(r("TRƯỜNG THPT PHÚ TÂN", { bold: true })),
      p(r("ĐỀ KIỂM TRA VẬT LÍ 12")),
      p(r("Môn thi: Vật lí   Thời gian: 45 PHÚT")),
      p(r("Mã đề: 101")),
      p(r("PHẦN I. Trắc nghiệm", { bold: true })),
      p(
        r("Câu 1: Biểu thức ") +
          '<m:oMath><m:r><m:t>v=±ω√(A²−x²)</m:t></m:r></m:oMath>' +
          r(" có góc α = 45°.")
      ),
      p(r("A. Một")),
      p(r("B. Hai", { underline: true })),
      p(r("C. Ba")),
      p(r("D. Bốn")),
      p(r("Câu 2: Đơn vị công suất là gì?")),
      p(r("A. J   ") + r("B. W", { red: true }) + r("   C. N   D. Pa")),
      p(r("PHẦN II. Đúng sai", { bold: true })),
      p(r("Câu 3: Xét dao động cơ:")),
      p(r("a)", { underline: true }) + r(" Biên độ dương.")),
      p(r("b) Pha ban đầu luôn dương.")),
      p(r("c)", { red: true }) + r(" Tần số dương.")),
      p(r("d) Cơ năng bằng không.")),
      p(r("PHẦN III. Trả lời ngắn", { bold: true })),
      p(r("Câu 4: Kết quả bằng bao nhiêu?")),
      p(r("Đáp án: 42")),
    ].join("");

    const templatePath = path.join(tmpDir, "DeGoc.docx");
    const templateBuf = await buildDocxBufferFromBodyXML(templateBody);
    await fs.promises.writeFile(templatePath, templateBuf);

    const parsed = await parseDocxBuffer(templateBuf, "DeGoc.docx");
    assert.equal(parsed.drafts.length, 4);

    const variants = makeVariants(parsed.drafts, 101, 2, true, {
      "Phần I": 3,
      "Phần II": 3,
      "Phần III": 0,
    });

    const info = defaultExamInfo();
    info.subject = "Vật lí";
    info.grade = "12";
    info.durationMinutes = "45";

    const singleOutPath = path.join(tmpDir, "OutTemplate.docx");
    const layoutSummary = await exportTemplateDocxWithReport(
      templatePath,
      variants,
      info,
      singleOutPath
    );
    assert.ok(layoutSummary.chosenFontSizePt === 13 || layoutSummary.chosenFontSizePt === 12);
    assert.equal(layoutSummary.variantEstimatedPages.length, 2);

    const outDocxZip = await JSZip.loadAsync(await fs.promises.readFile(singleOutPath));
    const docXml = await outDocxZip.file("word/document.xml")!.async("string");
    assertValidXml(docXml);
    // Preserves OMML math and Unicode symbols
    assert.ok(docXml.includes("<m:oMath>"));
    assert.ok(docXml.includes("45°"));
    // Contains variant codes and page break
    assert.ok(docXml.includes("101"));
    assert.ok(docXml.includes("102"));
    assert.ok(docXml.includes('w:val="oddPage"'));
    // Answer underline / red formatting was stripped from options
    assert.ok(!docXml.includes('FF0000'));

    // XLSX test (uses inlineStr cells inside xl/worksheets/sheet1.xml)
    const xlsxBuf = await exportAnswerXLSXBuffer(variants);
    const xlsxZip = await JSZip.loadAsync(xlsxBuf);
    const sheet1 = await xlsxZip.file("xl/worksheets/sheet1.xml")!.async("string");
    assertValidXml(sheet1);
    assert.ok(sheet1.includes("101"));
    assert.ok(sheet1.includes("102"));
    assert.ok(sheet1.includes("42"));

    // QR + TNMaker JSON test
    const tnStr = makeTNMakerAnswerString(variants[0]);
    assert.ok(tnStr.length > 0);
    const tnJson = buildTNMakerJSON(variants);
    assert.ok(tnJson.includes('"101"'));
    const qrs = await generateTNMakerQRCodes(variants);
    assert.equal(qrs.length, 1);
    assert.equal(qrs[0].data[0], 0x89);
    assert.equal(qrs[0].data[1], 0x50); // PNG magic
    assert.equal(decodeQRCodePNG(qrs[0].data), tnJson);

    // Full ZIP package test
    const zipPath = path.join(tmpDir, "DeGoc_TNMaker.zip");
    const pkg = await exportPackageWithReport({
      variants,
      sourceName: "DeGoc.docx",
      sourceFilePath: templatePath,
      info,
      destinationZipPath: zipPath,
    });
    assert.equal(pkg.outputPath, zipPath);
    const pkgZip = await JSZip.loadAsync(await fs.promises.readFile(zipPath));
    const fileNames = Object.keys(pkgZip.files);
    assert.ok(fileNames.includes("Đề gộp tất cả các mã đề.docx"));
    assert.ok(fileNames.includes("Mã đề 101.docx"));
    assert.ok(fileNames.includes("Mã đề 102.docx"));
    assert.ok(fileNames.includes("Đáp án.xlsx"));
    assert.ok(fileNames.includes("QRCode_TNMaker.png"));
    assert.ok(fileNames.includes("QrCode1.png"));

    // Plain fallback (sourceFilePath: null)
    const plainZipPath = path.join(tmpDir, "Plain_TNMaker.zip");
    await exportPackageWithReport({
      variants,
      sourceName: "Plain.docx",
      sourceFilePath: null,
      info,
      destinationZipPath: plainZipPath,
    });
    const plainZip = await JSZip.loadAsync(await fs.promises.readFile(plainZipPath));
    assert.ok(plainZip.file("Đề gộp tất cả các mã đề.docx"));
    assert.ok(plainZip.file("Mã đề 101.docx"));
  } finally {
    await fs.promises.rm(tmpDir, { recursive: true, force: true });
  }
});

test("topLevelXMLBlocks terminates on page breaks and soft line breaks", () => {
  const pageBreak = '<w:p><w:r><w:br w:type="page"/></w:r></w:p>';
  const softBreak = "<w:p><w:r><w:t>Dòng một</w:t><w:br/><w:t>dòng hai</w:t></w:r></w:p>";
  const stuckOptions = "<w:p><w:r><w:t>A. Một</w:t><w:br/><w:t>B. Hai</w:t></w:r></w:p>";
  const last = p(r("Câu 2: Cuối"));
  const blocks = topLevelXMLBlocks(
    p(r("Câu 1: Đầu")) + pageBreak + softBreak + stuckOptions + last
  );
  assert.deepEqual(
    blocks.map((b) => visibleText(b).trim()),
    ["Câu 1: Đầu", "", "Dòng một dòng hai", "A. Một", "B. Hai", "Câu 2: Cuối"]
  );
  assert.equal(blocks[1], pageBreak);
  assert.equal(blocks[5], last);
});

test("Export finishes when the Word file contains page breaks and soft line breaks", async () => {
  const buf = await buildDocxBufferFromBodyXML(
    [
      p(r("PHẦN I. Trắc nghiệm")),
      "<w:p><w:r><w:t>Câu 1: Lực là gì?</w:t><w:br/><w:t>Chọn câu đúng.</w:t></w:r></w:p>",
      p(r("A. Một")),
      p(r("B. Hai", { underline: true })),
      p(r("C. Ba")),
      p(r("D. Bốn")),
      p(r("PHẦN III. Trả lời ngắn")),
      p(r("Câu 2: Kết quả bằng bao nhiêu?")),
      p(r("Đáp án: 3,5")),
      '<w:p><w:r><w:br w:type="page"/></w:r></w:p>',
    ].join("")
  );
  const { drafts } = await parseDocxBuffer(buf, "NgatTrang.docx");
  assert.equal(drafts.length, 2);
  const variants = makeVariants(drafts, 1001, 3, true, { "Phần I": 3, "Phần III": 3 });
  const { zip } = await buildExportPackage({ variants, sourceBytes: buf, info: defaultExamInfo() });
  const pkg = await JSZip.loadAsync(zip);
  for (const code of [1001, 1002, 1003]) {
    const docx = await JSZip.loadAsync(await pkg.file(`Mã đề ${code}.docx`)!.async("uint8array"));
    const xml = await docx.file("word/document.xml")!.async("string");
    assertValidXml(xml);
    const text = visibleText(xml);
    assert.ok(text.includes("Lực là gì?") && text.includes("Chọn câu đúng."));
    assert.ok(text.includes("Kết quả bằng bao nhiêu?"));
  }
});

test("Combined file puts a blank page only after codes with an odd number of pages", async () => {
  // Each question takes one line and each of its options another.
  const exportWithQuestions = async (count: number, withTemplate: boolean) => {
    const body = [p(r("PHẦN I. Trắc nghiệm"))];
    for (let i = 1; i <= count; i++) {
      body.push(p(r(`Câu ${i}: Nội dung câu hỏi số ${i}?`)));
      for (const label of ["A", "B", "C", "D"]) {
        body.push(p(r(`${label}. ${"phương án trả lời ".repeat(4)}${label}${i}`, { underline: label === "A" })));
      }
    }
    const source = await buildDocxBufferFromBodyXML(body.join(""));
    const { drafts } = await parseDocxBuffer(source, "De.docx");
    assert.equal(drafts.length, count);
    const variants = makeVariants(drafts, 101, 3, true, { "Phần I": 1 });
    const { zip } = await buildExportPackage({
      variants,
      sourceBytes: withTemplate ? source : null,
      info: defaultExamInfo(),
    });
    const pkg = await JSZip.loadAsync(zip);
    const open = async (name: string) =>
      JSZip.loadAsync(await pkg.file(name)!.async("uint8array"));
    return {
      combined: await open("Đề gộp tất cả các mã đề.docx"),
      single: await open("Mã đề 101.docx"),
    };
  };
  const sections = async (docx: JSZip) => {
    const xml = await docx.file("word/document.xml")!.async("string");
    assertValidXml(xml);
    return xml.match(/<w:sectPr\b[\s\S]*?<\/w:sectPr>/g) ?? [];
  };
  const isBlank = (section: string) => section.includes('<w:type w:val="nextPage"/>');

  for (const withTemplate of [true, false]) {
    // One page per code: exam, blank, exam, blank, exam.
    const odd = await exportWithQuestions(3, withTemplate);
    const oddSections = await sections(odd.combined);
    assert.deepEqual(oddSections.map(isBlank), [false, true, false, true, false]);
    for (const section of oddSections) {
      // Exams restart at page 1 on a front side; blank pages carry on the numbering.
      assert.equal(section.includes('w:start="1"'), !isBlank(section));
      assert.equal(section.includes('<w:type w:val="oddPage"/>'), !isBlank(section));
    }
    assert.deepEqual((await sections(odd.single)).map(isBlank), [false]);

    // Two pages per code: the next one already starts on a new sheet.
    const even = await exportWithQuestions(12, withTemplate);
    assert.deepEqual((await sections(even.combined)).map(isBlank), [false, false, false]);

    if (withTemplate) {
      // The blank page must not inherit the header or footer of the code before it.
      const rels = await odd.combined.file("word/_rels/document.xml.rels")!.async("string");
      const types = await odd.combined.file("[Content_Types].xml")!.async("string");
      const ids = Array.from(oddSections[1].matchAll(/Reference w:type="\w+" r:id="(\w+)"/g), (m) => m[1]);
      assert.equal(ids.length, 6);
      for (const id of new Set(ids)) {
        const target = rels.match(new RegExp(`Id="${id}"[^>]*Target="([^"]+)"`))![1];
        assert.ok(types.includes(`PartName="/word/${target}"`));
        const part = await odd.combined.file(`word/${target}`)!.async("string");
        assertValidXml(part);
        assert.equal(visibleText(part).trim(), "");
      }
    }
  }
});

/** Exports one code from the given body and returns the visible text of its blocks. */
async function exportedLines(bodyXML: string, options: { withTemplate?: boolean } = {}) {
  const source = await buildDocxBufferFromBodyXML(bodyXML);
  const { drafts, info: parsed } = await parseDocxBuffer(source, "De.docx");
  const info = { ...defaultExamInfo(), subject: parsed.subject, grade: parsed.grade };
  const { zip, summary } = await buildExportPackage({
    variants: makeVariants(drafts, 101, 4, true, { "Phần I": 3, "Phần III": 1 }),
    sourceBytes: options.withTemplate === false ? null : source,
    info,
  });
  const pkg = await JSZip.loadAsync(zip);
  const codes: string[][] = [];
  for (const code of [101, 102, 103, 104]) {
    const docx = await JSZip.loadAsync(await pkg.file(`Mã đề ${code}.docx`)!.async("uint8array"));
    const xml = await docx.file("word/document.xml")!.async("string");
    assertValidXml(xml);
    const body = xml.slice(xml.indexOf("<w:body>") + 8, xml.lastIndexOf("<w:sectPr"));
    codes.push(topLevelXMLBlocks(body).map((b) => visibleText(b).trim()).filter(Boolean));
  }
  const combined = await JSZip.loadAsync(
    await pkg.file("Đề gộp tất cả các mã đề.docx")!.async("uint8array")
  );
  return { drafts, codes, summary, combined };
}

/** Enough of an exam header for the export to keep it instead of adding its own. */
const examHeader = [
  p(r("NĂM HỌC 2026 - 2027")),
  p(r("Họ và tên: ................ SBD: ........")),
  p(r("Mã đề 101")),
].join("");

const threeChoiceQuestions = [1, 2, 3].flatMap((i) => [
  p(r(`Câu ${i}: Câu hỏi số ${i}?`)),
  p(r(`A. a${i}`, { underline: true })),
  p(r(`B. b${i}`)),
  p(r(`C. c${i}`)),
  p(r(`D. d${i}`)),
]);

test("The source's end marker is neither a question nor shuffled with the last one", async () => {
  const notes = ["Thí sinh không được sử dụng tài liệu.", "Cán bộ coi thi không giải thích gì thêm."];
  const shortAnswers = [
    p(r("PHẦN III. Trả lời ngắn")),
    ...[1, 2, 3].flatMap((i) => [p(r(`Câu ${i}: Tính giá trị ${i}?`)), p(r(`Đáp án: ${i}5`))]),
  ];
  for (const marker of ["- HẾT -", "------ Hết ------", "HẾT", "…… HẾT ĐỀ THI ……", "HẾT./."]) {
    for (const extra of [[], shortAnswers]) {
      const { drafts, codes } = await exportedLines(
        [
          p(r("PHẦN I. Trắc nghiệm")),
          ...threeChoiceQuestions,
          ...extra,
          p(r(marker)),
          ...notes.map((n) => p(r(n))),
          p(r("ĐÁP ÁN: 1A 2A 3A")),
        ].join("")
      );
      assert.equal(drafts.length, extra.length > 0 ? 6 : 3);
      assert.ok(drafts.every((d) => !/hết|thí sinh|cán bộ/i.test(d.stem)));
      for (const lines of codes) {
        // One marker, then the notes; the answer key below it is not printed.
        assert.deepEqual(lines.slice(-3), ["- HẾT -", ...notes]);
        assert.equal(lines.filter((l) => /hết/i.test(l)).length, 1);
        assert.ok(!lines.some((l) => l.includes("1A 2A")));
      }
    }
  }

  // Questions after a marker in the middle of the file are kept.
  const { drafts, codes } = await exportedLines(
    [p(r("PHẦN I. Trắc nghiệm")), ...threeChoiceQuestions, p(r("- HẾT -")), ...shortAnswers].join("")
  );
  assert.equal(drafts.length, 6);
  assert.equal(codes[0].filter((l) => l === "- HẾT -").length, 1);
  assert.equal(codes[0][codes[0].length - 1], "- HẾT -");
});

test("The subject is printed in capitals, as VẬT LÝ, however the line is split into runs", async () => {
  const headers: Array<[string, string]> = [
    [p(r("MÔN: Vật lí")), "MÔN: VẬT LÝ"],
    [p(r("MÔN: ") + r("Vật ") + r("lí 12")), "MÔN: VẬT LÝ 12"],
    [p(r("Môn thi: Vật lý   Thời gian: 90 PHÚT")), "MÔN: VẬT LÝ   Thời gian: 45 phút"],
    [p(r("Môn: ") + r("Vật lí") + r(" - Thời gian làm bài: 90 phút")), "MÔN: VẬT LÝ - Thời gian làm bài: 45 phút"],
    [p(r("Môn Vật lí 12")), "MÔN: VẬT LÝ 12"],
    [p(r("Môn: Hóa học")), "MÔN: HÓA HỌC"],
  ];
  for (const [header, expected] of headers) {
    const body = [header, p(r("PHẦN I. Trắc nghiệm")), ...threeChoiceQuestions].join("");
    const { codes } = await exportedLines(examHeader + body);
    assert.equal(codes[0][3].replace(/\s+/g, " "), expected.replace(/\s+/g, " "));
    const plain = await exportedLines(body, { withTemplate: false });
    const subject = expected.match(/MÔN: ([^\d-]+?)(?=\s+(?:12|-|Thời)|$)/)![1];
    assert.ok(plain.codes[0].some((l) => l.startsWith(`Môn: ${subject}`)));
  }
});

test("(Đề thi có N trang) states the pages the exam really takes", async () => {
  const header = examHeader + p(r("(Đề thi có 4 trang)"));
  const oneOption = (i: number) =>
    ["A", "B", "C", "D"].map((l) => p(r(`${l}. ${"phương án trả lời ".repeat(4)}${l}${i}`))).join("");
  for (const [questions, pages] of [[3, 1], [12, 2]]) {
    const body = Array.from({ length: questions }, (_, i) => p(r(`Câu ${i + 1}: Hỏi?`)) + oneOption(i));
    const { codes, summary } = await exportedLines(header + p(r("PHẦN I. Trắc nghiệm")) + body.join(""));
    for (const lines of codes) assert.ok(lines.includes(`(Đề thi có ${pages} trang)`));
    assert.deepEqual(summary.variantEstimatedPages.map((v) => v.pages), [pages, pages, pages, pages]);
  }
});

test("countExamPages follows Word's line breaking, spacing and pagination rules", () => {
  const a4 = '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="964" w:right="1020" w:bottom="964" w:left="1020" w:gutter="0"/></w:sectPr>';
  const count = (xml: string) => countExamPages(xml, a4, STANDARD_13PT);
  const para = (text: string, pPr = "") =>
    `<w:p><w:pPr>${pPr}</w:pPr><w:r><w:rPr><w:sz w:val="26"/></w:rPr><w:t>${text}</w:t></w:r></w:p>`;
  // 745.5pt of page height holds 49 lines of 14.95pt.
  assert.equal(count(para("Một dòng").repeat(49)), 1);
  assert.equal(count(para("Một dòng").repeat(50)), 2);
  // Space after and space before overlap instead of adding up: 14.95 + 10 per paragraph.
  const spaced = para("Một dòng", '<w:spacing w:before="200" w:after="200"/>');
  assert.equal(count(spaced.repeat(29)), 1);
  assert.equal(count(spaced.repeat(30)), 2);
  // A heading kept with the next paragraph does not stay behind at the page end.
  const heading = para("PHẦN II", "<w:keepNext/>");
  assert.equal(count(para("Một dòng").repeat(97) + heading), 2);
  assert.equal(count(para("Một dòng").repeat(97) + heading + para("Một dòng")), 3);
  // Explicit page breaks and inline pictures count too.
  assert.equal(count(`${para("Một")}<w:p><w:r><w:br w:type="page"/></w:r></w:p>${para("Hai")}`), 2);
  const picture = '<w:p><w:r><w:drawing><wp:inline><wp:extent cx="3810000" cy="5080000"/></wp:inline></w:drawing></w:r></w:p>';
  assert.equal(count(picture), 1);
  assert.equal(count(picture.repeat(2)), 2);
  // Text flows beside a wrapped picture, and through both columns before the next page.
  const wrapped = picture.replace("<wp:inline>", "<wp:anchor>").replace("</wp:inline>", "<wp:wrapSquare/></wp:anchor>");
  assert.equal(count(wrapped + para("Một dòng").repeat(45)), 1);
  const twoColumns = a4.replace("</w:sectPr>", '<w:cols w:num="2" w:space="400"/></w:sectPr>');
  assert.equal(countExamPages(para("Một dòng").repeat(98), twoColumns, STANDARD_13PT), 1);
  assert.equal(countExamPages(para("Một dòng").repeat(99), twoColumns, STANDARD_13PT), 2);
});

test("Export enforces 4-page A4 13pt->12pt stepdown and isolates Môn thi / PHÚT table cells", async () => {
  const tmpDir = await fs.promises.mkdtemp(path.join(os.tmpdir(), "dtmix-fit-"));
  try {
    const tableHeader = `<w:tbl><w:tr><w:tc>${p(r("Môn thi: Vật lí"))}</w:tc><w:tc>${p(r("Thời gian: 45 PHÚT"))}</w:tc></w:tr></w:tbl>`;
    const longFiller = "Nội dung rất dài về dao động cơ học, con lắc lò xo, con lắc đơn và sóng cơ trong môi trường đàn hồi đẳng hướng ".repeat(5);
    const questionsXml: string[] = [];
    for (let i = 1; i <= 19; i++) {
      questionsXml.push(p(r(`Câu ${i}: ${longFiller}`)));
      questionsXml.push(p(r("A. Phương án thứ nhất dài vừa phải để đo chiều rộng dòng   ") + r("B. Phương án đúng", { underline: true })));
      questionsXml.push(p(r("C. Phương án thứ ba cũng dài vừa phải   D. Phương án thứ tư")));
    }

    const templateBody = [
      tableHeader,
      p(r("Mã đề: 201")),
      p(r("PHẦN I. Trắc nghiệm")),
      p(r("Bài toán thực tế tham khảo"), '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>'),
      ...questionsXml,
    ].join("");

    const templateBuf = await buildDocxBufferFromBodyXML(templateBody);
    const templatePath = path.join(tmpDir, "LongTemplate.docx");
    await fs.promises.writeFile(templatePath, templateBuf);

    const parsed = await parseDocxBuffer(templateBuf, "LongTemplate.docx");
    assert.ok(parsed.drafts.length >= 19);

    const variants = makeVariants(parsed.drafts, 201, 2, true, { "Phần I": 3 });
    const info = defaultExamInfo();
    info.subject = "Vật lí";
    info.durationMinutes = "60";
    info.pageFitMode = "fit4A4Pages";

    const outPath = path.join(tmpDir, "LongOut.docx");
    const summary = await exportTemplateDocxWithReport(templatePath, variants, info, outPath);
    assert.equal(summary.chosenFontSizePt, 12);
    assert.ok(summary.variantEstimatedPages.every((v) => v.pages <= 4));

    const outZip = await JSZip.loadAsync(await fs.promises.readFile(outPath));
    const docXml = await outZip.file("word/document.xml")!.async("string");
    assertValidXml(docXml);
    // Isolated metadata cells stay separate and format cleanly ("MÔN: ..." + "60 phút")
    assert.ok(docXml.includes("MÔN: VẬT LÝ"));
    assert.ok(docXml.includes("60 phút"));
    assert.ok(docXml.includes("Bài toán thực tế tham khảo"));
  } finally {
    await fs.promises.rm(tmpDir, { recursive: true, force: true });
  }
});

test("updateService compares SemVer, selects platform assets and checks updates", async () => {
  assert.equal(compareSemVer("v2.0.1", "2.0.0") > 0, true);
  assert.equal(compareSemVer("2.1.0", "v2.0.9") > 0, true);
  assert.equal(compareSemVer("2.0.0", "2.0.0-beta.1") > 0, true);
  assert.equal(compareSemVer("2.0.0", "v2.0.0"), 0);
  assert.equal(isNewerVersion("v2.0.1", "2.0.0"), true);
  assert.equal(isNewerVersion("v2.0.0", "2.0.0"), false);

  const sampleAssets: ReleaseAsset[] = [
    { name: "DTMix Setup 2.0.1.exe.blockmap", downloadUrl: "https://github.com/a", size: 100 },
    { name: "DTMix Setup 2.0.1.exe", downloadUrl: "https://github.com/setup", size: 7000 },
    { name: "DTMix 2.0.1.exe", downloadUrl: "https://github.com/portable", size: 6900 },
    { name: "DTMix-2.0.1-arm64-mac.zip", downloadUrl: "https://github.com/mac-arm64", size: 9000 },
    { name: "DTMix-2.0.1-x64-mac.zip", downloadUrl: "https://github.com/mac-x64", size: 9200 },
  ];

  assert.equal(
    selectBestAssetForPlatform(sampleAssets, {
      platform: "win32",
      arch: "x64",
      isPortableWin: false,
    })?.name,
    "DTMix Setup 2.0.1.exe"
  );
  assert.equal(
    selectBestAssetForPlatform(sampleAssets, {
      platform: "win32",
      arch: "x64",
      isPortableWin: true,
    })?.name,
    "DTMix 2.0.1.exe"
  );
  assert.equal(
    selectBestAssetForPlatform(sampleAssets, { platform: "darwin", arch: "arm64" })?.name,
    "DTMix-2.0.1-arm64-mac.zip"
  );
  assert.equal(
    selectBestAssetForPlatform(sampleAssets, { platform: "darwin", arch: "x64" })?.name,
    "DTMix-2.0.1-x64-mac.zip"
  );

  const mockCheck = await checkForUpdates({
    currentVersion: "2.0.0",
    platform: "win32",
    arch: "x64",
    isPortableWin: false,
    fetchImpl: (async () =>
      new Response(
        JSON.stringify({
          tag_name: "v2.0.1",
          html_url: "https://github.com/dtoffice1921/DTMix/releases/tag/v2.0.1",
          body: "Sửa lỗi và bổ sung nút cập nhật",
          assets: [
            {
              name: "DTMix Setup 2.0.1.exe",
              browser_download_url: "https://github.com/dtoffice1921/DTMix/releases/download/v2.0.1/DTMix%20Setup%202.0.1.exe",
              size: 12345,
            },
          ],
        }),
        { status: 200 }
      )) as typeof fetch,
  });
  assert.equal(mockCheck.hasUpdate, true);
  assert.equal(mockCheck.latestVersion, "2.0.1");
  assert.equal(mockCheck.recommendedAsset?.name, "DTMix Setup 2.0.1.exe");

  // A single universal macOS build is picked for both Apple Silicon and Intel
  const universalAssets: ReleaseAsset[] = [
    { name: "DTMix.Setup.2.1.0.exe", downloadUrl: "https://github.com/setup", size: 3000 },
    { name: "DTMix-2.1.0-universal-mac.zip", downloadUrl: "https://github.com/mac", size: 9000 },
  ];
  for (const arch of ["arm64", "x64"]) {
    assert.equal(
      selectBestAssetForPlatform(universalAssets, { platform: "darwin", arch })?.name,
      "DTMix-2.1.0-universal-mac.zip"
    );
  }
});

test("countExamPages allows for tall formulas, the footer and the size of the text itself", () => {
  const section = (footer: number, bottom = 964) =>
    `<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="964" w:right="1020" w:bottom="${bottom}" w:left="1020" w:footer="${footer}" w:gutter="0"/></w:sectPr>`;
  const count = (xml: string, sectPr = section(510), styles = "") =>
    countExamPages(xml, sectPr, STANDARD_13PT, styles);
  const line = (content: string) => `<w:p>${content}</w:p>`;
  const text = (value: string) => `<w:r><w:rPr><w:sz w:val="26"/></w:rPr><w:t>${value}</w:t></w:r>`;
  const m = (value: string) => `<m:r><m:t>${value}</m:t></m:r>`;
  // A page holds 49 lines of text, fewer with a fraction or a vector in each.
  const fraction = `<m:oMath><m:f><m:num>${m("F")}</m:num><m:den>${m("m")}</m:den></m:f></m:oMath>`;
  const vector = `<m:oMath><m:acc><m:accPr><m:chr m:val="\u20d7"/></m:accPr><m:e>${m("F")}</m:e></m:acc></m:oMath>`;
  assert.equal(count(line(text("Lực F")).repeat(49)), 1);
  assert.equal(count(line(text("Lực ") + fraction).repeat(45)), 2);
  assert.equal(count(line(text("Lực ") + vector).repeat(49)), 2);
  // The paragraph mark's size does not count when the text has the size of the styles.
  const styles =
    '<w:styles><w:docDefaults><w:rPrDefault><w:rPr><w:sz w:val="26"/></w:rPr></w:rPrDefault></w:docDefaults></w:styles>';
  const smallMark = "<w:p><w:pPr><w:rPr><w:sz w:val=\"20\"/></w:rPr></w:pPr><w:r><w:t>Một dòng</w:t></w:r></w:p>";
  assert.equal(count(smallMark.repeat(49), section(510), styles), 1);
  assert.equal(count(smallMark.repeat(50), section(510), styles), 2);
  // A footer too high for the bottom margin takes room from the text.
  assert.equal(count(line(text("Một dòng")).repeat(49), section(964)), 2);
  // Headroom tells a page that is just full from one with space to spare.
  const withHeadroom = (lines: number) =>
    countExamPages(line(text("Một dòng")).repeat(lines), section(510), STANDARD_13PT, "", 0.03);
  assert.equal(withHeadroom(47), 1);
  assert.equal(withHeadroom(49), 2);
});

test("Options set in a table are exported on tabs, in 1, 2 or 4 lines by their length", async () => {
  const cell = (content: string) => `<w:tc><w:tcPr><w:tcW w:w="2400" w:type="dxa"/></w:tcPr>${p(content)}</w:tc>`;
  const table = (rows: string[][]) =>
    `<w:tbl><w:tblPr/><w:tblGrid/>${rows.map((row) => `<w:tr>${row.map((c) => cell(c)).join("")}</w:tr>`).join("")}</w:tbl>`;
  const options = (texts: string[]) =>
    texts.map((text, i) => r(`${"ABCD"[i]}. ${text}`, { underline: i === 0 }));
  const short = options(["1 N", "2 N", "3 N", "4 N"]);
  const medium = options(["chuyển động thẳng đều", "chuyển động nhanh dần đều", "chuyển động chậm dần đều", "đứng yên"]);
  const long = options([1, 2, 3, 4].map((n) => `phương án ${n} rất dài ${"về lực tác dụng ".repeat(4)}`));
  const data = table([[r("Lực"), r("Gia tốc")], [r("5"), r("7")]]);
  const { drafts, codes, combined } = await exportedLines(
    [
      p(r("PHẦN I. Trắc nghiệm")),
      p(r("Câu 1: Câu ngắn?")), data, table([short]),
      p(r("Câu 2: Câu vừa?")), table([medium.slice(0, 2), medium.slice(2)]),
      p(r("Câu 3: Câu dài?")), table([long]),
    ].join("")
  );
  assert.equal(drafts.length, 3);
  // Only the table that belongs to the question itself is left in each code.
  const xml = await combined.file("word/document.xml")!.async("string");
  const tables = (xml.match(/<w:tbl>[\s\S]*?<\/w:tbl>/g) ?? []).map((t) => visibleText(t));
  const examTables = tables.filter((t) => !/Họ và tên|NĂM HỌC/.test(t));
  assert.equal(examTables.length, codes.length, JSON.stringify(examTables));
  assert.ok(examTables.every((t) => t.includes("Gia tốc")));
  const labels = (line: string) => (line.match(/[ABCD]\. /g) ?? []).map((l) => l[0]).join("");
  for (const lines of codes) {
    const after = (stem: string) => {
      const start = lines.findIndex((l) => l.includes(stem)) + 1;
      const rows: string[] = [];
      for (const line of lines.slice(start)) {
        if (line.startsWith("Câu ")) break;
        if (labels(line)) rows.push(labels(line));
      }
      return rows;
    };
    assert.deepEqual(after("Câu ngắn?"), ["ABCD"]);
    assert.deepEqual(after("Câu vừa?"), ["AB", "CD"]);
    assert.deepEqual(after("Câu dài?"), ["A", "B", "C", "D"]);
  }
});

test("An exam too long for four pages is set in roomy 13pt, a shorter one is squeezed to fit", async () => {
  const exam = (questions: number) =>
    [
      p(r("PHẦN I. Trắc nghiệm")),
      ...Array.from({ length: questions }, (_, i) =>
        p(r(`Câu ${i + 1}: ${"Nội dung câu hỏi khá dài. ".repeat(8)}số ${i + 1}?`)) +
        ["A", "B", "C", "D"].map((l) => p(r(`${l}. ${"phương án trả lời ".repeat(4)}${l}${i}`))).join("")
      ),
    ].join("");
  const lengthened = async (questions: number, withTemplate: boolean) => {
    const { summary } = await exportedLines(exam(questions), { withTemplate });
    return { size: summary.chosenFontSizePt, pages: Math.max(...summary.variantEstimatedPages.map((v) => v.pages)) };
  };
  for (const withTemplate of [true, false]) {
    assert.deepEqual(await lengthened(10, withTemplate), { size: 13, pages: 2 });
    assert.deepEqual(await lengthened(28, withTemplate), { size: 12, pages: 4 });
    const long = await lengthened(60, withTemplate);
    assert.equal(long.size, 13);
    assert.ok(long.pages > 4);
  }
});

test("Pictures and their captions are centred, sentences about a figure are not", async () => {
  const centred = (text: string) => p(r(text), '<w:jc w:val="center"/>');
  const captions = [
    "Hình 2. Đồ thị biểu diễn sự phụ thuộc của gia tốc vào hợp lực trong thí nghiệm.",
    "Hình 1.3: Đồ thị vận tốc – thời gian (v – t) của ô tô khi hãm phanh",
  ];
  const sentence = "Hình 2 mô tả đồ thị vận tốc theo thời gian của một ô tô chạy trên đường thẳng.";
  const own = "Trích từ sách giáo khoa Vật lí 10, bộ Kết nối tri thức với cuộc sống.";
  const { combined } = await exportedLines(
    [
      p(r("PHẦN I. Trắc nghiệm")),
      p(r("Câu 1: Hỏi?")), p(r(captions[0])), p(r(captions[1])), p(r(sentence)), centred(own),
      ...["A. 1", "B. 2", "C. 3", "D. 4"].map((o) => p(r(o))),
    ].join("")
  );
  const xml = await combined.file("word/document.xml")!.async("string");
  const alignments = (text: string) =>
    topLevelXMLBlocks(xml.slice(xml.indexOf("<w:body>") + 8, xml.lastIndexOf("<w:sectPr")))
      .filter((block) => visibleText(block).trim() === text)
      .map((block) => block.match(/<w:jc w:val="(\w+)"/)?.[1]);
  for (const text of [...captions, own]) assert.deepEqual(new Set(alignments(text)), new Set(["center"]), text);
  assert.deepEqual(new Set(alignments(sentence)), new Set(["both"]));
});

test("Questions that open with 'Chọn' are not taken for the answer of the one before", async () => {
  const numbered = '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>';
  const options = (right: number) =>
    ["A. một", "B. hai", "C. ba", "D. bốn"].map((o, i) => p(r(o, { underline: i === right })));
  const stems = ["Vật nào sau đây đứng yên?", "Chọn câu đúng.", "Chọn cụm từ phù hợp:", "Chọn phát biểu sai về lực."];
  const body = [p(r("PHẦN I. Trắc nghiệm")), ...stems.flatMap((s, i) => [p(r(s), numbered), ...options(i)])];
  const { drafts } = await parseDocxBuffer(await buildDocxBufferFromBodyXML(body.join("")), "De.docx");
  assert.deepEqual(drafts.map((d) => d.stem), stems);
  assert.deepEqual(drafts.map((d) => d.answerText), ["A", "B", "C", "D"]);
  // An answer on a line of its own is still read as one.
  const answered = [p(r("Câu 1: Hỏi?")), ...["A. 1", "B. 2", "C. 3", "D. 4"].map((o) => p(r(o))), p(r("Chọn C."))];
  const plain = await parseDocxBuffer(await buildDocxBufferFromBodyXML(answered.join("")), "De.docx");
  assert.deepEqual(plain.drafts.map((d) => d.answerText), ["C"]);
});

test("Each question is printed with its own answer even when import and template count differently", async () => {
  const names = ["lực", "khối lượng", "gia tốc", "vận tốc", "quãng đường"];
  const body = [
    p(r("Nội dung: Động lực học")),
    p(r("PHẦN I. Trắc nghiệm")),
    ...names.flatMap((name, i) => [
      p(r(`Câu ${i + 1}: Đơn vị của ${name} là gì?`)),
      ...["đúng", "sai một", "sai hai", "sai ba"].map((o, k) =>
        p(r(`${"ABCD"[k]}. ${o} của ${name}`, { underline: k === 0 }))
      ),
    ]),
  ];
  const source = await buildDocxBufferFromBodyXML(body.join(""));
  const { drafts } = await parseDocxBuffer(source, "De.docx");
  assert.equal(drafts.length, names.length, "text above the first part is not a question");
  for (const shift of [0, 1, -1]) {
    const shifted = drafts.map((d) => ({ ...d, sourceOrderInPart: Math.max(0, d.sourceOrderInPart + shift) }));
    const variants = makeVariants(shifted, 101, 1, true, { "Phần I": 3 });
    const { zip } = await buildExportPackage({ variants, sourceBytes: source, info: defaultExamInfo() });
    const docx = await JSZip.loadAsync(await (await JSZip.loadAsync(zip)).file("Mã đề 101.docx")!.async("uint8array"));
    const text = visibleText(await docx.file("word/document.xml")!.async("string"));
    for (const question of variants[0].questions) {
      const name = question.stem.match(/của (.*) là gì/)![1];
      const own = text.slice(text.indexOf(`Đơn vị của ${name} là`)).split("Câu ")[0];
      assert.match(own, new RegExp(`${question.answerText}\\.\\s*đúng của ${name}`), `shift ${shift}`);
    }
  }
});

test("Questions that differ in little more than a formula are each printed once, with their own answer", async () => {
  const fraction = (num: string, den: string) =>
    `<m:oMath><m:f><m:num><m:r><m:t>${num}</m:t></m:r></m:num><m:den><m:r><m:t>${den}</m:t></m:r></m:den></m:f></m:oMath>`;
  const gas = (formula: string) =>
    r("Một lượng khí lí tưởng ở nhiệt độ 27 °C có áp suất 2 atm. Biết ") + formula + r(", tính thể tích khí theo lít.");
  const numbered = (i: number, formula = "") =>
    r(`Tính đại lượng thứ ${i} khi áp suất ${i + 2} atm`) + formula + r(". Làm tròn đến hàng đơn vị.");
  const exams: string[][] = [
    // Same words, another fraction.
    [gas(fraction("V1", "V2")), gas(fraction("p1", "p2"))],
    // The same fraction upside down: only the place in the part tells them apart.
    [gas(fraction("V1", "V2")), gas(fraction("V2", "V1"))],
    // The numbers of one question are those of its neighbour's label and answer.
    [0, 1, 2, 3, 4, 5].map((i) => numbered(i, i === 2 ? fraction("a", "b") : "")),
  ];
  const answers = ["0,5", "2", "4", "3", "198", "517"];
  const plain = (xml: string) => visibleText(xml).replace(/\s+/g, "");

  for (const stems of exams) {
    const body = [
      p(r("PHẦN III. Câu trắc nghiệm trả lời ngắn.")),
      ...stems.flatMap((stem, i) => [p(r(`Câu ${i + 1}. `) + stem), p(r(`Đáp án: ${answers[i]}`))]),
    ];
    const source = await buildDocxBufferFromBodyXML(body.join(""));
    const { drafts } = await parseDocxBuffer(source, "De.docx");
    assert.equal(drafts.length, stems.length);
    const variants = makeVariants(drafts, 101, 3, true, { "Phần III": 1 });
    const { zip } = await buildExportPackage({ variants, sourceBytes: source, info: defaultExamInfo() });
    const exported = await JSZip.loadAsync(zip);
    for (const variant of variants) {
      const docx = await JSZip.loadAsync(await exported.file(`Mã đề ${variant.code}.docx`)!.async("uint8array"));
      const text = plain(await docx.file("word/document.xml")!.async("string"));
      for (const question of variant.questions) {
        const stem = plain(stems[answers.indexOf(question.answerText)]);
        assert.ok(text.includes(`Câu${question.number}.${stem}`), `code ${variant.code}, question ${question.number}`);
      }
    }
  }
});

test("An option is read and printed whole however it is laid out", async () => {
  const mark = (text: string, right: boolean) => r(text, { underline: right });
  const cell = (...paragraphs: string[]) =>
    `<w:tc><w:tcPr><w:tcW w:w="2400" w:type="dxa"/></w:tcPr>${paragraphs.join("")}</w:tc>`;
  const table = (...rows: string[][]) =>
    `<w:tbl><w:tblPr/><w:tblGrid/>${rows.map((row) => `<w:tr>${row.join("")}</w:tr>`).join("")}</w:tbl>`;
  const each = (render: (label: string, i: number) => string) => ["A", "B", "C", "D"].map(render);
  // The right option of question n says "đúng n", in whatever way it is laid out.
  const text = (n: number, i: number) => (i === 2 ? `đúng ${n}` : `sai ${n}${i}`);
  const layouts: Array<(n: number) => string> = [
    // Labels in cells of their own.
    (n) => table(each((l, i) => cell(p(mark(`${l}.`, i === 2))) + cell(p(r(text(n, i)))))),
    // Labels above their content, in the same cell.
    (n) => table(each((l, i) => cell(p(mark(`${l}.`, i === 2)), p(r(text(n, i)))))),
    // Every option in two paragraphs.
    (n) => each((l, i) => p(mark(`${l}. ${text(n, i)}`, i === 2)) + p(r(`phần sau ${l}${n}`))).join(""),
    // One of them in two paragraphs.
    (n) => each((l, i) => p(mark(`${l}. ${text(n, i)}`, i === 2)) + (i === 1 ? p(r("tiếp theo")) : "")).join(""),
    // All on one line, and a letter that is not a label.
    (n) => p(each((l, i) => mark(`${l}. ${text(n, i)} của xe A. `, i === 2)).join("<w:r><w:tab/></w:r>")),
    // A soft break inside an option.
    (n) => each((l, i) => p(mark(`${l}. ${text(n, i)}`, i === 2) + "<w:r><w:br/></w:r>" + r("dòng hai"))).join(""),
  ];
  const besideStem = `${layouts.length + 1}`;
  const body = [
    p(r("PHẦN I. Trắc nghiệm")),
    ...layouts.map((layout, k) => p(r(`Câu ${k + 1}: Hỏi thứ ${k + 1}?`)) + layout(k + 1)),
    // Options that start on the line of the question.
    p(r(`Câu ${besideStem}: Hỏi thứ ${besideStem}? A. sai một B. sai hai `) + mark("C. ", true) + r(`đúng ${besideStem} N. D. sai ba`)),
  ].join("");
  const { drafts } = await parseDocxBuffer(await buildDocxBufferFromBodyXML(body), "De.docx");
  assert.equal(drafts.length, layouts.length + 1);
  drafts.forEach((draft, k) => {
    assert.deepEqual(draft.options.map((o) => o[0]).join(""), "ABCD", `layout ${k + 1}`);
    assert.equal(draft.answerText, "C", `layout ${k + 1}`);
    assert.match(draft.options[2], new RegExp(`^C\\. đúng ${k + 1}`));
  });
  assert.equal(drafts[2].options[1], "B. sai 31 phần sau B3");
  assert.equal(drafts[2].options[3], "D. sai 33 phần sau D3");
  assert.equal(drafts[3].options[1], "B. sai 41 tiếp theo");

  const source = await buildDocxBufferFromBodyXML(body);
  const variants = makeVariants(drafts, 101, 3, true, { "Phần I": 3 });
  const { zip } = await buildExportPackage({ variants, sourceBytes: source, info: defaultExamInfo() });
  const files = await JSZip.loadAsync(zip);
  for (const variant of variants) {
    const docx = await JSZip.loadAsync(await files.file(`Mã đề ${variant.code}.docx`)!.async("uint8array"));
    const xml = await docx.file("word/document.xml")!.async("string");
    assert.ok(!xml.includes("dtmixOption"));
    const printed = visibleText(xml).replace(/\s+/g, " ");
    for (const question of variant.questions) {
      const n = question.stem.match(/thứ (\d)/)![1];
      const own = printed.slice(printed.indexOf(`Hỏi thứ ${n}?`)).split("Câu ")[0];
      for (const option of question.options) {
        assert.ok(own.includes(option.replace(/\s+/g, " ").trim()), `${variant.code}/${n}: ${option} in ${own}`);
      }
      assert.match(own, new RegExp(`${question.answerText}\\. ?đúng ${n}`));
    }
  }
});

test("What follows option D stays with its question only when it belongs there", async () => {
  const numbered = '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>';
  const options = ["A. một", "B. hai", "C. ba", "D. bốn"].map((o) => p(r(o))).join("");
  const read = async (body: string) =>
    (await parseDocxBuffer(await buildDocxBufferFromBodyXML(body), "De.docx")).drafts;
  // The next question has no number at all.
  const unnumbered = await read([p(r("PHẦN I. Trắc nghiệm")), p(r("Câu 1: Hỏi?")), options, p(r("Một vật rơi. Tính g?")), options].join(""));
  assert.deepEqual(unnumbered.map((d) => d.stem), ["Hỏi?", "Một vật rơi. Tính g?"]);
  assert.ok(unnumbered.every((d) => d.options.length === 4 && d.options[3] === "D. bốn"));
  // Options in two paragraphs each, then a question numbered by Word.
  const twoEach = ["A. một", "B. hai", "C. ba", "D. bốn"].map((o) => p(r(o)) + p(r("thêm"))).join("");
  const automatic = await read([p(r("PHẦN I. Trắc nghiệm")), p(r("Hỏi?"), numbered), twoEach, p(r("Hỏi nữa?"), numbered), options].join(""));
  assert.deepEqual(automatic.map((d) => [d.stem, d.options[3]]), [["Hỏi?", "D. bốn thêm"], ["Hỏi nữa?", "D. bốn"]]);
  // Bare numbers, and units that look like labels.
  const numbers = await read(
    [p(r("Câu 1: Hỏi?")), p(r("A. 5 B. 6 C. 7 D. 8")), p(r("Câu 2: Hỏi?")), p(r("A. 5 C. B. 6 C. C. 7 C. D. 8 C."))].join("")
  );
  assert.deepEqual(numbers.map((d) => d.options), [
    ["A. 5", "B. 6", "C. 7", "D. 8"],
    ["A. 5 C.", "B. 6 C.", "C. 7 C.", "D. 8 C."],
  ]);
  // Sub-questions of an essay are not options.
  const essay = await read([p(r("PHẦN IV. Tự luận")), p(r("Câu 1: Một vật rơi.")), p(r("a) Tính g.")), p(r("b) Tính v."))].join(""));
  assert.deepEqual(essay.map((d) => [d.type, d.stem.split("\n").length]), [["essay", 3]]);
});

test("Questions after a section break keep their pictures, and 'trường' in one is not the school", async () => {
  const picture = '<w:r><w:pict><v:shape xmlns:v="urn:schemas-microsoft-com:vml" style="width:50pt;height:50pt"/></w:pict></w:r>';
  const options = ["A. một", "B. hai", "C. ba", "D. bốn"].map((o) => p(r(o))).join("");
  const section = '<w:p><w:pPr><w:sectPr><w:type w:val="continuous"/><w:pgSz w:w="11906" w:h="16838"/></w:sectPr></w:pPr></w:p>';
  const { combined, codes } = await exportedLines(
    [
      p(r("Câu 1: Điện từ ") + r("trường") + r(" là gì?")), options,
      section,
      p(r("Câu 2: Xem hình bên.")), p(picture), options,
    ].join("")
  );
  const xml = await combined.file("word/document.xml")!.async("string");
  assert.equal((xml.match(/<w:pict>/g) ?? []).length, codes.length);
  for (const lines of codes) assert.ok(lines.some((line) => line.includes("Điện từ trường là gì?")), lines.join("|"));
});

test("Empty headers and footers of the combined file are too low to push the text down", async () => {
  const { combined } = await exportedLines([p(r("PHẦN I. Trắc nghiệm")), ...threeChoiceQuestions].join(""));
  const names = Object.keys(combined.files).filter((n) => /^word\/(?:header|footer)[^/]*\.xml$/.test(n));
  let empty = 0;
  for (const name of names) {
    const xml = await combined.file(name)!.async("string");
    if (visibleText(xml).trim() || xml.includes("instrText")) continue;
    empty += 1;
    assert.match(xml, /w:line="20" w:lineRule="exact"/, name);
  }
  assert.ok(empty > 0);
});

test("Export auto-arranges 4 separate-paragraph options into 1 row (fixed tabs), 2 rows, or 4 rows", async () => {
  const tmpDir = await fs.promises.mkdtemp(path.join(os.tmpdir(), "dtmix-grid-"));
  try {
    // Long stem (>200 chars in run XML) to ensure firstNonEmptyTextValue early-return doesn't corrupt T_TAG_CAPTURE_REGEX.
    const longStemText =
      "Câu 1: Trong một thí nghiệm đo tốc độ tức thời của một xe lăn bằng cổng quang điện nối với đồng hồ đo thời gian hiện số, kết quả đo được là";
    const templateBody = [
      p(r("PHẦN I. Trắc nghiệm")),
      // Q1: 4 separate paragraphs, short answers -> 1 row with 4 fixed tab stops
      p(r(longStemText)),
      p(r("A. ") + r("50 m/s.", { underline: true })),
      p(r("B. ") + r("5,0 m/s.")),
      p(r("C. ") + r("0,5 m/s.")),
      p(r("D. ") + r("0,08 m/s.")),
      // Q2: another short 4-paragraph question -> identical 1-row fixed tab stops
      p(r("Câu 2: Giá trị của gia tốc là bao nhiêu?")),
      p(r("A. 1 m/s²")),
      p(r("B. ") + r("2 m/s²", { red: true })),
      p(r("C. 3 m/s²")),
      p(r("D. 4 m/s²")),
      // Q3: medium options -> 2 rows with 2 tab stops
      p(r("Câu 3: Kết quả đo chiều dài thanh kim loại là")),
      p(r("A. ") + r("L = 12,45 ± 0,02 mm.", { underline: true })),
      p(r("B. L = 12,45 ± 0,02 cm.")),
      p(r("C. L = (12,45 ± 0,02) cm.")),
      p(r("D. L = 12,45 cm ± 0,02.")),
      // Q4: long options -> 4 rows
      p(r("Câu 4: Phát biểu nào sau đây đúng nhất?")),
      p(r("A. ") + r("Cho biết hướng và khoảng cách từ vị trí đầu đến vị trí cuối cùng của vật chuyển động.", { underline: true })),
      p(r("B. Luôn luôn có độ lớn lớn hơn hoặc bằng quãng đường vật đi được trong chuyển động cong.")),
      p(r("C. Cho biết quãng đường thực tế mà vật đã đi được trên toàn bộ quỹ đạo chuyển động.")),
      p(r("D. Là đại lượng vô hướng luôn mang giá trị dương trong mọi hệ quy chiếu.")),
    ].join("");

    const buf = await buildDocxBufferFromBodyXML(templateBody);
    const tplPath = path.join(tmpDir, "GridTpl.docx");
    await fs.promises.writeFile(tplPath, buf);

    const parsed = await parseDocxBuffer(buf, "GridTpl.docx");
    assert.equal(parsed.drafts.length, 4);

    const variants = makeVariants(parsed.drafts, 1401, 1, true, { "Phần I": 3 });
    const outPath = path.join(tmpDir, "GridOut.docx");
    await exportTemplateDocxWithReport(tplPath, variants, defaultExamInfo(), outPath);

    const outZip = await JSZip.loadAsync(await fs.promises.readFile(outPath));
    const docXml = await outZip.file("word/document.xml")!.async("string");
    assertValidXml(docXml);

    const paras = docXml.match(/<w:p\b[\s\S]*?<\/w:p>/g) || [];
    const oneRowTabs: string[] = [];
    let twoRowCount = 0;
    let fourRowCount = 0;
    for (const para of paras) {
      const text = para.replace(/<[^>]+>/g, "").trim();
      if (/^A\./.test(text) && text.includes("B.") && text.includes("C.") && text.includes("D.")) {
        const stops = Array.from(para.matchAll(/w:pos="(\d+)"/g))
          .map((m) => m[1])
          .join(",");
        oneRowTabs.push(stops);
      } else if (/^A\./.test(text) && text.includes("B.") && !text.includes("C.")) {
        twoRowCount++;
      } else if (/^A\./.test(text) && !text.includes("B.")) {
        fourRowCount++;
      }
    }

    assert.equal(oneRowTabs.length, 2, "Both Q1 and Q2 should lay out on 1 row");
    assert.equal(oneRowTabs[0], oneRowTabs[1], "All 1-row questions must share identical fixed tab stops");
    assert.equal(oneRowTabs[0].split(",").length, 4, "1-row layout must define 4 tab stops");
    assert.equal(twoRowCount, 1, "Q3 should lay out on 2 rows");
    assert.equal(fourRowCount, 1, "Q4 should lay out on 4 rows");
  } finally {
    await fs.promises.rm(tmpDir, { recursive: true, force: true });
  }
});

test("MixingEngine rule 1 shuffles only question order, rule 2 shuffles only answers", () => {
  const drafts: ImportedQuestionDraft[] = Array.from({ length: 12 }, (_, i) => ({
    id: `r${i}`,
    number: i + 1,
    part: "Phần I",
    type: "multipleChoice",
    stem: `Câu ${i + 1}`,
    options: ["A. một", "B. hai", "C. ba", "D. bốn"],
    assertions: [],
    answerText: "A",
    mediaFileNames: [],
    sourcePart: "Phần I",
    sourceOrderInPart: i,
    hasContentEdits: false,
    hasStemEdits: false,
  }));

  for (let attempt = 0; attempt < 5; attempt++) {
    const [questionsOnly] = makeVariants(drafts, 101, 1, true, { "Phần I": 1 });
    for (const q of questionsOnly.questions) {
      assert.deepEqual(q.options, ["A. một", "B. hai", "C. ba", "D. bốn"]);
      assert.equal(q.answerText, "A");
    }

    const [answersOnly] = makeVariants(drafts, 101, 1, true, { "Phần I": 2 });
    assert.deepEqual(
      answersOnly.questions.map((q) => q.sourceNumber),
      drafts.map((d) => d.number)
    );
    for (const q of answersOnly.questions) {
      const correct = q.options.find((opt) => opt.startsWith(`${q.answerText}.`));
      assert.equal(correct?.slice(3), "một");
    }
  }
});
