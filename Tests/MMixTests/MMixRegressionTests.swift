import XCTest
@testable import MMix

final class MMixRegressionTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MMixTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }

    private func makeMinimalDocx(
        documentBodyXML: String,
        footerXML: String? = nil,
        pagesCount: Int = 2
    ) throws -> URL {
        let workDir = try makeTempDir()
        let pkgDir = workDir.appendingPathComponent("pkg", isDirectory: true)
        try FileManager.default.createDirectory(at: pkgDir.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: pkgDir.appendingPathComponent("word/_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: pkgDir.appendingPathComponent("docProps"), withIntermediateDirectories: true)

        let footerOverride = footerXML == nil
            ? ""
            : "<Override PartName=\"/word/footer1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml\"/>"
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
            <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
            <Default Extension="xml" ContentType="application/xml"/>
            <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
            <Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>
            \(footerOverride)
        </Types>
        """

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
            <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>
        </Relationships>
        """

        let footerRel = footerXML == nil
            ? ""
            : "<Relationship Id=\"rIdFooter1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer\" Target=\"footer1.xml\"/>"
        let docRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
            \(footerRel)
        </Relationships>
        """

        let appXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">
            <Pages>\(pagesCount)</Pages>
        </Properties>
        """

        let footerRef = footerXML == nil
            ? ""
            : "<w:footerReference w:type=\"default\" r:id=\"rIdFooter1\"/>"
        let docXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
            <w:body>\(documentBodyXML)<w:sectPr>\(footerRef)<w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1000" w:right="1000" w:bottom="1000" w:left="1000" w:header="709" w:footer="709" w:gutter="0"/></w:sectPr></w:body>
        </w:document>
        """

        try Data(contentTypes.utf8).write(to: pkgDir.appendingPathComponent("[Content_Types].xml"))
        try Data(rootRels.utf8).write(to: pkgDir.appendingPathComponent("_rels/.rels"))
        try Data(docRels.utf8).write(to: pkgDir.appendingPathComponent("word/_rels/document.xml.rels"))
        try Data(appXML.utf8).write(to: pkgDir.appendingPathComponent("docProps/app.xml"))
        try Data(docXML.utf8).write(to: pkgDir.appendingPathComponent("word/document.xml"))
        if let footerXML {
            try Data(footerXML.utf8).write(to: pkgDir.appendingPathComponent("word/footer1.xml"))
        }

        let docxURL = workDir.appendingPathComponent("fixture.docx")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qr", docxURL.path, "."]
        zip.currentDirectoryURL = pkgDir
        zip.standardError = FileHandle.nullDevice
        try zip.run()
        zip.waitUntilExit()
        XCTAssertEqual(zip.terminationStatus, 0)
        return docxURL
    }

    private func readEntry(from docxURL: URL, entry: String) throws -> String {
        let pipe = Pipe()
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-p", docxURL.path, entry]
        unzip.standardOutput = pipe
        unzip.standardError = FileHandle.nullDevice
        try unzip.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        unzip.waitUntilExit()
        XCTAssertEqual(unzip.terminationStatus, 0)
        return String(decoding: data, as: UTF8.self)
    }

    // 1.1: Answer key integrity with duplicate / "[Công thức]" options and assertions
    func testMixingEnginePreservesAnswerKeyForDuplicateAndFormulaOptions() {
        let mcDraft = ImportedQuestionDraft(
            number: 1,
            part: "Phần I",
            type: .multipleChoice,
            stem: "Chọn công thức đúng:",
            options: ["A. [Công thức]", "B. [Công thức]", "C. [Công thức]", "D. [Công thức]"],
            assertions: [],
            answerText: "C",
            mediaFileNames: [],
            sourcePart: "Phần I",
            sourceOrderInPart: 0
        )
        let tfDraft = ImportedQuestionDraft(
            number: 1,
            part: "Phần II",
            type: .trueFalse,
            stem: "Các mệnh đề sau đúng hay sai:",
            options: [],
            assertions: ["a) [Công thức]", "b) [Công thức]", "c) Mệnh đề giống nhau", "d) Mệnh đề giống nhau"],
            answerText: "b, d",
            mediaFileNames: [],
            sourcePart: "Phần II",
            sourceOrderInPart: 0
        )

        let variants = MixingEngine.makeVariants(
            from: [mcDraft, tfDraft],
            startCode: 101,
            count: 25,
            keepPartOrder: true,
            rules: ["Phần I": 3, "Phần II": 3]
        )
        XCTAssertEqual(variants.count, 25)

        let mcLabels = ["A", "B", "C", "D"]
        let tfLabels = ["a", "b", "c", "d"]

        for variant in variants {
            let mcQ = variant.questions.first(where: { $0.part == "Phần I" })
            XCTAssertNotNil(mcQ)
            if let mcQ {
                let expectedIndex = mcQ.sourceOptionIndices.firstIndex(of: 2) // original "C"
                XCTAssertNotNil(expectedIndex)
                if let expectedIndex {
                    XCTAssertEqual(mcQ.answerText, mcLabels[expectedIndex])
                }
            }

            let tfQ = variant.questions.first(where: { $0.part == "Phần II" })
            XCTAssertNotNil(tfQ)
            if let tfQ {
                let expectedSet = Set(tfQ.sourceAssertionIndices.enumerated().compactMap { newIdx, origIdx in
                    (origIdx == 1 || origIdx == 3) ? tfLabels[newIdx] : nil
                })
                let actualSet = Set(tfQ.answerText.split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                })
                XCTAssertEqual(actualSet, expectedSet)
                XCTAssertEqual(actualSet.count, 2)
            }
        }
    }

    // 2.1: Word import part/question/note/textbox/color/underline/answer key recognition
    func testWordImportRecognizesPartsQuestionsAndIgnoresFalseMarks() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm nhiều phương án</w:t></w:r></w:p>
        <w:p><w:r><w:t>Thí sinh trả lời từ câu 1 đến câu 2. Mỗi câu hỏi thí sinh chỉ chọn một phương án.</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Trong phần 1 của thí nghiệm, hãy trình bày lời giải ngắn cho hiện tượng sau:</w:t></w:r></w:p>
        <w:p><w:r><w:t>Lưu ý: Lấy g = 10 m/s².</w:t></w:r></w:p>
        <w:p><w:r><w:rPr><w:color w:val="0000FF"/></w:rPr><w:t>A. </w:t></w:r><w:r><w:t>Vật </w:t></w:r><w:r><w:rPr><w:u w:val="single"/></w:rPr><w:t>không</w:t></w:r><w:r><w:t> chuyển động</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. Vật đứng yên</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. Vật rơi tự do</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. Vật trượt đều</w:t></w:r></w:p>
        <w:p><w:r><w:t>Đáp án đúng: C</w:t></w:r></w:p>
        <w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>Câu 2. Giá trị đo được là</w:t></w:r><w:drawing><w:txbxContent><w:p><w:r><w:t>hình hộp</w:t></w:r></w:p></w:txbxContent></w:drawing><w:br/><w:r><w:rPr><w:color w:val="FF0000"/></w:rPr><w:t>A. 2</w:t></w:r><w:br/><w:r><w:t>B. 20</w:t></w:r><w:br/><w:r><w:t>C. 30</w:t></w:r><w:br/><w:r><w:t>D. 40</w:t></w:r></w:p>
        <w:p><w:r><w:t>PHẦN IV. Tự luận</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Viết phương trình dao động.</w:t></w:r></w:p>
        """
        let docxURL = try makeMinimalDocx(documentBodyXML: bodyXML)
        let result = try WordImportService.parse(url: docxURL)

        XCTAssertEqual(result.drafts.count, 3)

        let q1 = result.drafts[0]
        XCTAssertEqual(q1.part, "Phần I")
        XCTAssertEqual(q1.type, .multipleChoice)
        XCTAssertTrue(q1.stem.contains("phần 1"))
        XCTAssertTrue(q1.stem.contains("Lưu ý: Lấy g = 10 m/s²"))
        XCTAssertEqual(q1.options.count, 4)
        XCTAssertEqual(q1.answerText, "C")

        let q2 = result.drafts[1]
        XCTAssertEqual(q2.part, "Phần I")
        XCTAssertTrue(q2.stem.contains("Giá trị đo được là"))
        XCTAssertTrue(q2.stem.contains("hình hộp"))
        XCTAssertEqual(q2.options, ["A. 2", "B. 20", "C. 30", "D. 40"])
        XCTAssertEqual(q2.answerText, "A")

        let q3 = result.drafts[2]
        XCTAssertEqual(q3.part, "Phần IV")
        XCTAssertEqual(q3.type, .essay)
    }

    // 1.2, 1.4, 1.6, 1.7, 3.1, 3.4: Options inside <w:tbl>, OMML preserved, valid XML, page count preserved
    @MainActor
    func testExportTemplateDocxWithOptionTableProducesValidXML() throws {
        let headerTable = """
        <w:tbl>
            <w:tblGrid><w:gridCol w:w="5000"/><w:gridCol w:w="5000"/></w:tblGrid>
            <w:tr>
                <w:tc><w:p><w:r><w:t>TRƯỜNG THPT A</w:t><w:br/></w:r><w:r><w:t>----------</w:t><w:br/></w:r><w:r><w:t>(Đề thi có 2 trang)</w:t></w:r></w:p></w:tc>
                <w:tc><w:p><w:r><w:t>ĐỀ KIỂM TRA</w:t><w:br/></w:r><w:r><w:t>NĂM HỌC 2026 - 2027</w:t><w:br/></w:r><w:r><w:t>MÔN: VẬT LÍ</w:t><w:br/></w:r><w:r><w:t>Thời gian làm bài: 45 phút</w:t></w:r></w:p></w:tc>
            </w:tr>
        </w:tbl>
        <w:tbl>
            <w:tblGrid><w:gridCol w:w="5000"/><w:gridCol w:w="2500"/><w:gridCol w:w="2500"/></w:tblGrid>
            <w:tr>
                <w:tc><w:tcPr><w:tcW w:w="5000" w:type="dxa"/></w:tcPr><w:p><w:r><w:t>Họ và tên: ........</w:t></w:r></w:p></w:tc>
                <w:tc><w:tcPr><w:tcW w:w="2500" w:type="dxa"/></w:tcPr><w:p><w:r><w:t>Số báo danh: ....</w:t></w:r></w:p></w:tc>
                <w:tc><w:tcPr><w:tcW w:w="2500" w:type="dxa"/></w:tcPr><w:p><w:r><w:t>Mã đề 101</w:t></w:r></w:p></w:tc>
            </w:tr>
        </w:tbl>
        """
        let bodyXML = """
        \(headerTable)
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Phát biểu nào </w:t></w:r><w:r><w:rPr><w:u w:val="single"/></w:rPr><w:t>không</w:t></w:r><w:r><w:t> đúng với </w:t></w:r><m:oMath><m:r><m:t>x=1</m:t></m:r></m:oMath><w:r/></w:p>
        <w:tbl>
            <w:tblGrid><w:gridCol w:w="5000"/><w:gridCol w:w="5000"/></w:tblGrid>
            <w:tr>
                <w:tc><w:p><w:r><w:t>A. 10</w:t></w:r></w:p></w:tc>
                <w:tc><w:p><w:r><w:rPr><w:highlight w:val="yellow"/></w:rPr><w:t>B. 20</w:t></w:r></w:p></w:tc>
            </w:tr>
            <w:tr>
                <w:tc><w:p><w:r><w:t>C. 30</w:t></w:r></w:p></w:tc>
                <w:tc><w:p><w:r><w:t>D. 40</w:t></w:r></w:p></w:tc>
            </w:tr>
        </w:tbl>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 2)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 1)

        let variants = MixingEngine.makeVariants(
            from: imported.drafts,
            startCode: 101,
            count: 2,
            keepPartOrder: true,
            rules: ["Phần I": 3]
        )

        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("out.docx")
        try MixerExportService.exportTemplateDocx(
            sourceURL: sourceURL,
            variants: variants,
            info: ExamExportInfo(title: "ĐỀ KIỂM TRA", school: "TRƯỜNG THPT A", group: "", subject: "VẬT LÍ", grade: "12", academicYear: "2026 - 2027", durationMinutes: "45"),
            to: outputURL
        )

        let exportedDocXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertNoThrow(try XMLDocument(xmlString: exportedDocXML, options: []))
        XCTAssertTrue(exportedDocXML.contains("<m:oMath><m:r><m:t>x=1</m:t></m:r></m:oMath>"))
        XCTAssertTrue(exportedDocXML.contains("<w:u w:val=\"single\"/>"))
        XCTAssertFalse(exportedDocXML.contains("<w:highlight w:val=\"yellow\"/>"))
        XCTAssertFalse(exportedDocXML.contains("<w:r/><w:rPr"))
        XCTAssertTrue(exportedDocXML.contains("(Đề thi có 2 trang)"))
        XCTAssertFalse(exportedDocXML.contains("(Đề thi có 4 trang)"))
        XCTAssertTrue(exportedDocXML.contains("<w:pgMar w:top=\"1000\""))

        let appXML = try readEntry(from: outputURL, entry: "docProps/app.xml")
        XCTAssertTrue(appXML.contains("<Pages>4</Pages>")) // 2 variants * 2 template pages
    }

    // 1.3: Edited drafts & split questions exported cleanly without duplicating Câu 1
    @MainActor
    func testExportTemplateDocxPreservesEditedAndSplitQuestions() throws {
        // Case A: Template has two questions stuck in one <w:p>, auto-split at import time
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Nội dung gốc câu một. Câu 2. Nội dung gốc câu hai.</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. Đáp án 1</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. Đáp án 2</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. Đáp án 3</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. Đáp án 4</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 2)

        // Case B: User manually splits a stuck draft via splitIfMultiple() and edits options
        let stuckDraft = ImportedQuestionDraft(
            number: 1,
            part: "Phần I",
            type: .multipleChoice,
            stem: "Nội dung gốc câu một.\nCâu 2. Nội dung gốc câu hai.",
            options: ["A. Đáp án 1", "B. Đáp án 2", "C. Đáp án 3", "D. Đáp án 4"],
            assertions: [],
            answerText: "B",
            mediaFileNames: [],
            sourcePart: "Phần I",
            sourceOrderInPart: 0
        )
        XCTAssertTrue(stuckDraft.hasMultipleQuestions)
        guard let (q1Base, q2) = stuckDraft.splitIfMultiple() else {
            return XCTFail("Expected splitIfMultiple() to split stuck question")
        }
        var q1 = q1Base
        q1.options = ["A. Mới 1", "B. Mới 2", "C. Mới 3", "D. Mới 4"]
        q1.answerText = "A"
        q1.hasContentEdits = true

        let variants = MixingEngine.makeVariants(
            from: [q1, q2],
            startCode: 201,
            count: 1,
            keepPartOrder: true,
            rules: ["Phần I": 0]
        )

        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("split-edited.docx")
        try MixerExportService.exportTemplateDocx(
            sourceURL: sourceURL,
            variants: variants,
            info: ExamExportInfo(),
            to: outputURL
        )

        let exportedDocXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertNoThrow(try XMLDocument(xmlString: exportedDocXML, options: []))
        XCTAssertTrue(exportedDocXML.contains("Nội dung gốc câu một."))
        XCTAssertTrue(exportedDocXML.contains("Nội dung gốc câu hai."))
        XCTAssertTrue(exportedDocXML.contains("Mới 1"))
        XCTAssertEqual(exportedDocXML.components(separatedBy: "Nội dung gốc câu một.").count - 1, 1)
        XCTAssertEqual(exportedDocXML.components(separatedBy: "Nội dung gốc câu hai.").count - 1, 1)
    }

    // 1.5: Unicode (NFD decomposed Vietnamese & UTF-16 surrogate pair) when stripping labels
    @MainActor
    func testExportTemplateDocxUnicodeLabelStripping() throws {
        // NFD decomposed "Ca\u{0302}u 1. " and "Đie\u{0323}\u{0302}n ti\u{0301}ch 🔬"
        let nfdLabel = "Ca\u{0302}u 1. "
        let nfdStem = "Đie\u{0323}\u{0302}n ti\u{0301}ch 🔬"
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>\(nfdLabel)</w:t></w:r><w:r><w:t>\(nfdStem)</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. </w:t></w:r><w:r><w:t>🔬 Giá trị 1</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. Giá trị 2</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. Giá trị 3</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. Giá trị 4</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 1)

        let variants = MixingEngine.makeVariants(
            from: imported.drafts,
            startCode: 301,
            count: 1,
            keepPartOrder: true,
            rules: ["Phần I": 0]
        )

        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("unicode.docx")
        try MixerExportService.exportTemplateDocx(
            sourceURL: sourceURL,
            variants: variants,
            info: ExamExportInfo(),
            to: outputURL
        )

        let exportedDocXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertNoThrow(try XMLDocument(xmlString: exportedDocXML, options: []))
        XCTAssertTrue(exportedDocXML.contains(nfdStem))
        XCTAssertTrue(exportedDocXML.contains("🔬 Giá trị 1"))
    }

    // 3.3: Excel answer sheet includes Phần column and valid XML
    @MainActor
    func testExportAnswerXLSXIncludesPartColumnAndValidXML() throws {
        let q1 = ImportedQuestionDraft(number: 1, part: "Phần I", type: .multipleChoice, stem: "Q1", options: ["A. 1", "B. 2", "C. 3", "D. 4"], assertions: [], answerText: "B", mediaFileNames: [])
        let q2 = ImportedQuestionDraft(number: 1, part: "Phần II", type: .trueFalse, stem: "Q2", options: [], assertions: ["a) 1", "b) 2", "c) 3", "d) 4"], answerText: "a, c", mediaFileNames: [])
        let variants = MixingEngine.makeVariants(from: [q1, q2], startCode: 101, count: 2, keepPartOrder: true, rules: [:])

        let outDir = try makeTempDir()
        let xlsxURL = outDir.appendingPathComponent("answers.xlsx")
        try MixerExportService.exportAnswerXLSX(variants: variants, to: xlsxURL)

        let sheetXML = try readEntry(from: xlsxURL, entry: "xl/worksheets/sheet1.xml")
        XCTAssertNoThrow(try XMLDocument(xmlString: sheetXML, options: []))
        XCTAssertTrue(sheetXML.contains("Phần"))
        XCTAssertTrue(sheetXML.contains("Phần I"))
        XCTAssertTrue(sheetXML.contains("Phần II"))
        XCTAssertTrue(sheetXML.contains("ĐSĐS"))
    }

    // Bug 1: Options/assertions separated by <w:br/> inside the same <w:p> are shuffled and answer marks stripped
    @MainActor
    func testExportTemplateDocxShufflesSoftBreakOptionsAndStripsMarks() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Chọn giá trị đúng:</w:t></w:r><w:br/><w:r><w:t>A. 10</w:t></w:r><w:br/><w:r><w:rPr><w:u w:val="single"/><w:color w:val="FF0000"/></w:rPr><w:t>B. 20</w:t></w:r><w:br/><w:r><w:t>C. 30</w:t></w:r><w:br/><w:r><w:t>D. 40</w:t></w:r></w:p>
        <w:p><w:r><w:t>PHẦN II. Đúng sai</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Xét các mệnh đề:</w:t></w:r></w:p>
        <w:p><w:r><w:t>a) Sai 1</w:t><w:br/></w:r><w:r><w:rPr><w:u w:val="single"/></w:rPr><w:t>b) Đúng 2</w:t><w:br/></w:r><w:r><w:t>c) Sai 3</w:t><w:br/></w:r><w:r><w:t>d) Sai 4</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 2)
        XCTAssertEqual(imported.drafts[0].answerText, "B")
        XCTAssertEqual(imported.drafts[1].answerText, "b")

        let variants = MixingEngine.makeVariants(
            from: imported.drafts,
            startCode: 401,
            count: 20,
            keepPartOrder: true,
            rules: ["Phần I": 3, "Phần II": 3]
        )
        guard let shuffledVariant = variants.first(where: { v in
            let q1 = v.questions.first(where: { $0.part == "Phần I" })
            let q2 = v.questions.first(where: { $0.part == "Phần II" })
            return q1?.sourceOptionIndices != [0, 1, 2, 3] && q2?.sourceAssertionIndices != [0, 1, 2, 3]
        }) else {
            return XCTFail("Expected at least one variant with shuffled MC options and TF assertions")
        }

        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("soft-break.docx")
        try MixerExportService.exportTemplateDocx(
            sourceURL: sourceURL,
            variants: [shuffledVariant],
            info: ExamExportInfo(),
            to: outputURL
        )

        let exportedDocXML = try readEntry(from: outputURL, entry: "word/document.xml")
        let doc = try XMLDocument(xmlString: exportedDocXML, options: [])
        XCTAssertFalse(exportedDocXML.contains("<w:u"))
        XCTAssertFalse(exportedDocXML.contains("FF0000"))

        let paragraphTexts = (try doc.nodes(forXPath: "//*[local-name()='body']/*[local-name()='p']"))
            .map { $0.stringValue ?? "" }
            .joined(separator: "\n")

        let q1 = try XCTUnwrap(shuffledVariant.questions.first(where: { $0.part == "Phần I" }))
        for opt in q1.options {
            XCTAssertTrue(paragraphTexts.contains(opt), "Missing shuffled MC option '\(opt)' in exported XML")
        }
        let q2 = try XCTUnwrap(shuffledVariant.questions.first(where: { $0.part == "Phần II" }))
        for ass in q2.assertions {
            XCTAssertTrue(paragraphTexts.contains(ass), "Missing shuffled TF assertion '\(ass)' in exported XML")
        }
    }

    // Bug 2: replacingQuestionNumber must expand self-closing <w:p/> inside <w:tbl> safely
    @MainActor
    func testReplacingQuestionNumberSafelyHandlesSelfClosingParagraphInTable() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:tbl>
            <w:tblGrid><w:gridCol w:w="9000"/></w:tblGrid>
            <w:tr>
                <w:tc><w:p/><w:p><w:r><w:t>Câu 1. Nội dung nằm sau đoạn trống</w:t></w:r></w:p></w:tc>
            </w:tr>
        </w:tbl>
        <w:p><w:r><w:t>A. 1</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. 2</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. 3</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. 4</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 1)

        let variants = MixingEngine.makeVariants(from: imported.drafts, startCode: 501, count: 1, keepPartOrder: true, rules: ["Phần I": 0])
        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("table-self-closing-p.docx")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: ExamExportInfo(), to: outputURL)

        let exportedDocXML = try readEntry(from: outputURL, entry: "word/document.xml")
        let doc = try XMLDocument(xmlString: exportedDocXML, options: [])
        let orphanRunsInCells = try doc.nodes(forXPath: "//*[local-name()='tc']/*[local-name()='r']")
        XCTAssertTrue(orphanRunsInCells.isEmpty, "Found <w:r> directly inside <w:tc> outside <w:p>")
        let tableParagraphText = (try doc.nodes(forXPath: "//*[local-name()='tc']/*[local-name()='p']"))
            .map { $0.stringValue ?? "" }
            .joined(separator: " ")
        XCTAssertTrue(tableParagraphText.contains("Câu 1."))
    }

    // Bug 3: stripAnswerFormatting removes all reddish colors recognized by WordImportService.isReddishColor
    @MainActor
    func testStripAnswerFormattingRemovesAllReddishColorsDetectedAtImport() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:rPr><w:color w:val="0000FF"/></w:rPr><w:t>Câu 1. Chọn câu đúng:</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. 100</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. 200</w:t></w:r></w:p>
        <w:p><w:r><w:rPr><w:color w:val="EE0000"/></w:rPr><w:t>C. 300</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. 400</w:t></w:r></w:p>
        <w:p><w:r><w:t>PHẦN II. Đúng sai</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Đánh giá:</w:t></w:r></w:p>
        <w:p><w:r><w:t>a) Sai</w:t></w:r></w:p>
        <w:p><w:r><w:rPr><w:color w:val="crimson"/></w:rPr><w:t>b) Đúng</w:t></w:r></w:p>
        <w:p><w:r><w:t>c) Sai nữa</w:t></w:r></w:p>
        <w:p><w:r><w:t>d) Vẫn sai</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 2)
        XCTAssertEqual(imported.drafts[0].answerText, "C")
        XCTAssertEqual(imported.drafts[1].answerText, "b")

        let variants = MixingEngine.makeVariants(from: imported.drafts, startCode: 601, count: 1, keepPartOrder: true, rules: ["Phần I": 0, "Phần II": 0])
        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("reddish-colors.docx")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: ExamExportInfo(), to: outputURL)

        let exportedDocXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertNoThrow(try XMLDocument(xmlString: exportedDocXML, options: []))
        XCTAssertFalse(exportedDocXML.contains("EE0000"))
        XCTAssertFalse(exportedDocXML.contains("crimson"))
        XCTAssertTrue(exportedDocXML.contains("0000FF"))
    }

    // Bug 4: wasInlineSplit drafts entering branch 5 in WordImportService.parse must set hasContentEdits
    @MainActor
    func testWasInlineSplitDraftsAreMarkedAsEditedOnImplicitNumPrBranch() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Câu đầu tiên.</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. 1</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. 2</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. 3</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. 4</w:t></w:r></w:p>
        <w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>Nội dung bị kẹt thứ nhất. Câu 3. Nội dung bị kẹt thứ hai.</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. X</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. Y</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. Z</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. W</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 3)
        XCTAssertTrue(imported.drafts[1].hasContentEdits, "Branch 5 draft from wasInlineSplit should have hasContentEdits = true")
        XCTAssertTrue(imported.drafts[2].hasContentEdits)

        let variants = MixingEngine.makeVariants(from: imported.drafts, startCode: 701, count: 1, keepPartOrder: true, rules: ["Phần I": 0])
        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("branch5-split.docx")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: ExamExportInfo(), to: outputURL)

        let exportedDocXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertNoThrow(try XMLDocument(xmlString: exportedDocXML, options: []))
        XCTAssertEqual(exportedDocXML.components(separatedBy: "Nội dung bị kẹt thứ nhất.").count - 1, 1)
        XCTAssertEqual(exportedDocXML.components(separatedBy: "Nội dung bị kẹt thứ hai.").count - 1, 1)
    }

    // Bug 5: splitStemIfContainsImage must ignore <w:pPr>/<w:pict> and split inline image into centered paragraph
    @MainActor
    func testSplitStemIfContainsImageWorksWithParagraphProperties() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:pPr><w:spacing w:after="120"/><w:ind w:firstLine="360"/></w:pPr><w:r><w:t>Câu 1. Quan sát đồ thị dao động điều hòa như hình vẽ bên dưới đây:</w:t></w:r><w:r><w:drawing><wp:inline><a:graphic/></wp:inline></w:drawing></w:r></w:p>
        <w:p><w:r><w:t>A. 1</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. 2</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. 3</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. 4</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 1)

        let variants = MixingEngine.makeVariants(from: imported.drafts, startCode: 801, count: 1, keepPartOrder: true, rules: ["Phần I": 0])
        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("split-image.docx")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: ExamExportInfo(), to: outputURL)

        let exportedDocXML = try readEntry(from: outputURL, entry: "word/document.xml")
        let doc = try XMLDocument(xmlString: exportedDocXML, options: [])
        let paragraphs = try doc.nodes(forXPath: "//*[local-name()='body']/*[local-name()='p']")
        let stemParagraph = paragraphs.first { ($0.stringValue ?? "").contains("Quan sát đồ thị") }
        let imageParagraph = paragraphs.first { $0.xmlString.contains("w:drawing") }

        XCTAssertNotNil(stemParagraph)
        XCTAssertNotNil(imageParagraph)
        XCTAssertFalse(stemParagraph?.xmlString.contains("w:drawing") ?? true)
        XCTAssertTrue(imageParagraph?.xmlString.contains("w:val=\"center\"") ?? false)
    }

    // Regression: split-run part header, bareRunRegex backtracking, keepNext/trailing blanks, AlternateContent textbox, and period-joined inline options
    @MainActor
    func testExportTemplateDocxPreservesSplitRunPartIIAndNoCorruptRunsOrBlankGaps() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r w:rsidRPr="00AD6C99"><w:rPr><w:sz w:val="26"/></w:rPr><w:t xml:space="preserve">Câu 1: Nội dung có </w:t></w:r><w:r><w:t>nhiều ý.</w:t></w:r></w:p>
        <w:p><w:r><w:t xml:space="preserve">A. Ý một.</w:t></w:r><w:r><w:t xml:space="preserve">B. Ý hai.</w:t></w:r></w:p>
        <w:p><w:r><w:t xml:space="preserve">C. Ý ba.</w:t></w:r><w:r><w:t xml:space="preserve">D. Ý bốn.</w:t></w:r></w:p>
        <w:p><w:r><w:t>P</w:t></w:r><w:r><w:t xml:space="preserve">HẦN </w:t></w:r><w:r><w:t>II. Câu trắc nghiệm đúng sai. Thí sinh trả lời từ câu 1 đến câu 1.</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1: Cho thông tin sau:</w:t></w:r></w:p>
        <w:p><w:r><w:t>a) Đúng 1</w:t></w:r></w:p>
        <w:p><w:r><w:t>b) Sai 2</w:t></w:r></w:p>
        <w:p><w:r><w:t>c) Sai 3</w:t></w:r></w:p>
        <w:p><w:r><w:t>d) Sai 4</w:t></w:r></w:p>
        <w:p><w:r><w:t>PHẦN III. Trả lời ngắn</w:t></w:r></w:p>
        <w:p><w:pPr><w:keepNext/><w:keepLines/></w:pPr><w:r w:rsidRPr="00AD6C99"><w:rPr><w:b/></w:rPr><w:t xml:space="preserve">Câu 1: Bảng số liệu</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. 12</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 2: Tổng di</w:t></w:r><w:r><w:drawing><w:txbxContent><w:p><w:r><w:t>NDL</w:t></w:r></w:p></w:txbxContent></w:drawing></w:r><w:r><w:t>ện tích rừng của nước ta năm 2024 là 14,9 triệu ha.</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. 34</w:t></w:r></w:p>
        <w:p/><w:p/><w:p/>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 4)
        XCTAssertEqual(imported.drafts[0].options.count, 4)
        XCTAssertEqual(imported.drafts[1].part, "Phần II")
        XCTAssertEqual(imported.drafts[2].part, "Phần III")

        let variants = MixingEngine.makeVariants(
            from: imported.drafts,
            startCode: 901,
            count: 1,
            keepPartOrder: true,
            rules: ["Phần I": 0, "Phần II": 0, "Phần III": 0]
        )
        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("split-part-and-runs.docx")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: ExamExportInfo(), to: outputURL)

        let exportedDocXML = try readEntry(from: outputURL, entry: "word/document.xml")
        let doc = try XMLDocument(xmlString: exportedDocXML, options: [])

        // Must never insert <w:rPr> inside <w:t>
        let nestedRPrInT = try doc.nodes(forXPath: "//*[local-name()='t']/*[local-name()='rPr']")
        XCTAssertTrue(nestedRPrInT.isEmpty, "Found <w:rPr> nested inside <w:t>")

        // Part II must appear AFTER Part I question and include its assertion content
        guard let p1Range = exportedDocXML.range(of: "Nội dung có"),
              let p2HeaderRange = exportedDocXML.range(of: "Câu trắc nghiệm đúng sai"),
              let p2AssertionRange = exportedDocXML.range(of: "Đúng 1") else {
            return XCTFail("Missing expected Part I or Part II content")
        }
        XCTAssertTrue(p1Range.upperBound < p2HeaderRange.lowerBound, "Phần II header was merged before Phần I question")
        XCTAssertTrue(p2HeaderRange.upperBound < p2AssertionRange.lowerBound, "Phần II assertions missing after Phần II header")

        // Part headers keep <w:keepNext/> to stay attached to Câu 1, whereas question
        // paragraphs must strip keepNext/keepLines and remove trailing empty gaps before - HẾT -.
        let bodyParagraphs = try doc.nodes(forXPath: "//*[local-name()='body']/*[local-name()='p']")
        for p in bodyParagraphs {
            let text = p.stringValue ?? ""
            let xml = p.xmlString
            if text.contains("Câu 1:") || text.contains("Câu 2:") {
                XCTAssertFalse(xml.contains("<w:keepNext"), "Question paragraph still had <w:keepNext/>: \(text)")
                XCTAssertFalse(xml.contains("<w:keepLines"), "Question paragraph still had <w:keepLines/>: \(text)")
            }
        }
        let emptyTailCount = bodyParagraphs.dropLast().reversed().prefix { ($0.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        XCTAssertEqual(emptyTailCount, 0)
    }

    func testHasMultipleQuestionsIgnoresCrossReferenceToSameOrMidSentenceQuestion() {
        let crossRef = ImportedQuestionDraft(
            number: 2,
            part: "Phần I",
            type: .multipleChoice,
            stem: "Dựa vào kết quả Câu 1: hãy chọn phát biểu đúng.",
            options: ["A. 1", "B. 2", "C. 3", "D. 4"],
            assertions: [],
            answerText: "A",
            mediaFileNames: []
        )
        XCTAssertFalse(crossRef.hasMultipleQuestions)

        let sameNumRef = ImportedQuestionDraft(
            number: 1,
            part: "Phần I",
            type: .multipleChoice,
            stem: "Nhắc lại nội dung. Câu 1: giả sử v = 0.",
            options: ["A. 1", "B. 2", "C. 3", "D. 4"],
            assertions: [],
            answerText: "A",
            mediaFileNames: []
        )
        XCTAssertFalse(sameNumRef.hasMultipleQuestions)
    }

    @MainActor
    func testQuestionExportServicePreservesShuffledOrderAndWritesPDF() throws {
        let q1 = Question(code: "Q1", grade: 12, type: .shortAnswer, stem: "Câu hỏi thứ nhất")
        let q2 = Question(code: "Q2", grade: 12, type: .shortAnswer, stem: "Câu hỏi thứ hai")
        let exam = Exam(title: "Đề kiểm tra", grade: 12, durationMinutes: 45, academicYear: "2026-2027")
        let eq1 = ExamQuestion(position: 1, points: 1.0, question: q1, part: .part1)
        let eq2 = ExamQuestion(position: 2, points: 1.0, question: q2, part: .part1)

        let outDir = try makeTempDir()
        let docxURL = outDir.appendingPathComponent("shuffled-legacy.docx")
        try QuestionExportService.exportExamDocx(exam: exam, questions: [eq2, eq1], includeAnswerKey: false, to: docxURL)
        let docXML = try readEntry(from: docxURL, entry: "word/document.xml")
        guard let pos2 = docXML.range(of: "1. Câu hỏi thứ hai"),
              let pos1 = docXML.range(of: "2. Câu hỏi thứ nhất") else {
            return XCTFail("Expected renumbered shuffled order in exported legacy DOCX")
        }
        XCTAssertTrue(pos2.lowerBound < pos1.lowerBound)

        let pdfURL = outDir.appendingPathComponent("shuffled-legacy.pdf")
        try QuestionExportService.exportExamPDF(exam: exam, variants: [[eq2, eq1]], includeAnswerKey: false, to: pdfURL)
        let pdfData = try Data(contentsOf: pdfURL)
        XCTAssertTrue(pdfData.starts(with: Data("%PDF-".utf8)))
    }

    func testExportTemplateDocxEnforcesA4PortraitUniform13ptAndNextPageSections() throws {
        let questionsXML = (1...10).map { idx in
            """
            <w:p><w:r><w:rPr><w:sz w:val="28"/></w:rPr><w:t xml:space="preserve">Câu \(idx): Một vật dao động điều hòa với phương trình đơn giản trong bài kiểm tra số \(idx).</w:t></w:r></w:p>
            <w:p><w:r><w:t xml:space="preserve">A. 1 cm    B. 2 cm    C. 3 cm    D. 4 cm</w:t></w:r></w:p>
            """
        }.joined()
        let bodyXML = """
        <w:p><w:r><w:rPr><w:sz w:val="22"/></w:rPr><w:t>PHẦN I. Câu trắc nghiệm nhiều phương án lựa chọn.</w:t></w:r></w:p>
        <w:p><w:r><w:br w:type="page"/></w:r></w:p>
        \(questionsXML)
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 2)
        let imported = try WordImportService.parse(url: sourceURL)
        let variants = MixingEngine.makeVariants(
            from: imported.drafts,
            startCode: 301,
            count: 2,
            keepPartOrder: true,
            rules: ["Phần I": 3]
        )

        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("a4-13pt.docx")
        let summary = try MixerExportService.exportTemplateDocxWithReport(
            sourceURL: sourceURL,
            variants: variants,
            info: ExamExportInfo(pageFitMode: .fit4A4Pages),
            to: outputURL
        )

        XCTAssertEqual(summary.chosenFontSizePt, 13)
        XCTAssertTrue(summary.exceedingFourPagesCodes.isEmpty)

        let docXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertTrue(docXML.contains("<w:pgSz w:w=\"11906\" w:h=\"16838\"/>"))
        XCTAssertFalse(docXML.contains("<w:pgSz w:w=\"12240\""))
        XCTAssertTrue(docXML.contains("<w:type w:val=\"nextPage\"/>"))
        XCTAssertFalse(docXML.contains("<w:br w:type=\"page\"/>"))
        XCTAssertTrue(docXML.contains("<w:sz w:val=\"26\"/>"))
        XCTAssertFalse(docXML.contains("<w:sz w:val=\"28\"/>"))
        XCTAssertFalse(docXML.contains("<w:sz w:val=\"22\"/>"))
    }

    func testExportTemplateDocxStepsDownUniformlyTo12ptToFitFourA4Pages() throws {
        // 40 multi-line questions fit in <= 4 A4 pages at 12 pt, while overflowing 4 pages at 13 pt.
        let longStem = String(repeating: "Một chất điểm chuyển động thẳng biến đổi đều trên trục tọa độ với gia tốc không đổi trong thí nghiệm. ", count: 3)
        let questionsXML = (1...40).map { idx in
            """
            <w:p><w:r><w:rPr><w:sz w:val="28"/></w:rPr><w:t xml:space="preserve">Câu \(idx): \(longStem)Giá trị câu \(idx) là bao nhiêu?</w:t></w:r></w:p>
            <w:p><w:r><w:t xml:space="preserve">A. 10 m/s    B. 20 m/s    C. 30 m/s    D. 40 m/s</w:t></w:r></w:p>
            """
        }.joined()
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Câu trắc nghiệm nhiều phương án lựa chọn.</w:t></w:r></w:p>
        \(questionsXML)
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 5)
        let imported = try WordImportService.parse(url: sourceURL)
        let variants = MixingEngine.makeVariants(
            from: imported.drafts,
            startCode: 401,
            count: 2,
            keepPartOrder: true,
            rules: ["Phần I": 3]
        )

        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("a4-stepdown-12pt.docx")
        let summary = try MixerExportService.exportTemplateDocxWithReport(
            sourceURL: sourceURL,
            variants: variants,
            info: ExamExportInfo(pageFitMode: .fit4A4Pages),
            to: outputURL
        )

        XCTAssertEqual(summary.chosenFontSizePt, 12)
        XCTAssertTrue(summary.exceedingFourPagesCodes.isEmpty)

        let docXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertTrue(docXML.contains("<w:pgSz w:w=\"11906\" w:h=\"16838\"/>"))
        XCTAssertTrue(docXML.contains("<w:sz w:val=\"24\"/>"))
        XCTAssertFalse(docXML.contains("<w:sz w:val=\"26\"/>"))
        XCTAssertFalse(docXML.contains("<w:sz w:val=\"28\"/>"))

        // Verify line spacing is never below 1.0 (240 twips)
        let lineRegex = try NSRegularExpression(pattern: #"w:line="(\d+)""#)
        for match in lineRegex.matches(in: docXML, range: NSRange(docXML.startIndex..<docXML.endIndex, in: docXML)) {
            if let r = Range(match.range(at: 1), in: docXML), let val = Int(docXML[r]) {
                XCTAssertGreaterThanOrEqual(val, 240)
            }
        }
    }

    func testExportReportsVariantsExceedingFourPagesWithoutTruncatingContent() throws {
        let longBody = String(repeating: "Khảo sát quá trình đẳng nhiệt của một lượng khí lí tưởng xác định trong xi lanh có pít tông di động. ", count: 3)
        let drafts = (1...55).map { idx in
            ImportedQuestionDraft(
                number: idx,
                part: "Phần I",
                type: .multipleChoice,
                stem: "\(longBody)Câu hỏi giữ nguyên đầy đủ số \(idx).",
                options: ["A. Giá trị 1", "B. Giá trị 2", "C. Giá trị 3", "D. Giá trị 4"],
                assertions: [],
                answerText: "A",
                mediaFileNames: []
            )
        }
        let variants = MixingEngine.makeVariants(
            from: drafts,
            startCode: 501,
            count: 2,
            keepPartOrder: true,
            rules: ["Phần I": 0]
        )

        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("a4-overflow.docx")
        let summary = try MixerExportService.exportDocxWithReport(
            variants: variants,
            info: ExamExportInfo(pageFitMode: .fit4A4Pages),
            to: outputURL
        )

        XCTAssertEqual(summary.chosenFontSizePt, 12)
        XCTAssertEqual(summary.exceedingFourPagesCodes, [501, 502])

        let docXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertTrue(docXML.contains("<w:pgSz w:w=\"11906\" w:h=\"16838\"/>"))
        XCTAssertTrue(docXML.contains("<w:type w:val=\"nextPage\"/>"))
        XCTAssertTrue(docXML.contains("Câu hỏi giữ nguyên đầy đủ số 1."))
        XCTAssertTrue(docXML.contains("Câu hỏi giữ nguyên đầy đủ số 55."))
        XCTAssertFalse(docXML.contains("<w:sz w:val=\"22\"/>"))
    }

    func testExportTemplateDocxEliminatesStrayTabsAndPreventsTwoColTabOverflow() throws {
        // Reproduces 3 tab-jumping patterns:
        // 1. Trailing/inter-option <w:tab/> inside runs (<w:tab/><w:t> </w:t> and <w:t>...</w:t><w:tab/>)
        // 2. 45-char 2-column options that would overflow half-page tab stops on A4
        // 3. Stems with inherited <w:tabs> + leading <w:tab/> and right-aligned "(Đơn vị: mm)" using 11 tabs
        let bodyXML = """
        <w:p><w:pPr><w:tabs><w:tab w:val="left" w:pos="5529"/></w:tabs></w:pPr><w:r><w:t>PHẦN I. Câu trắc nghiệm nhiều phương án lựa chọn.</w:t></w:r></w:p>
        <w:p><w:pPr><w:tabs><w:tab w:val="left" w:pos="2851"/><w:tab w:val="left" w:pos="5422"/></w:tabs></w:pPr><w:r><w:tab/><w:t xml:space="preserve">Câu 1: Đặc điểm địa hình vùng núi nước ta là gì?</w:t></w:r></w:p>
        <w:p><w:r><w:t xml:space="preserve">A. Hoàng Liên Sơn.</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t xml:space="preserve">B. Hoành Sơn.</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t xml:space="preserve">C. Bạch Mã.</w:t><w:tab/></w:r><w:r><w:tab/></w:r><w:r><w:t xml:space="preserve">D. Tam Điệp.</w:t><w:tab/></w:r></w:p>
        <w:p><w:r><w:t>Câu 2: Phát biểu nào sau đây đúng về lãnh thổ Việt Nam?</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. có bờ biển dài.</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>B. tiếp giáp biển Đông.</w:t></w:r></w:p>
        <w:p><w:r><w:t xml:space="preserve">C. có vùng đất rộng lớn hơn vùng biển.</w:t><w:tab/><w:t xml:space="preserve"> </w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>D. nằm trong vùng xích đạo.</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 3: Theo chiều bắc - nam, nhiệt độ thay đổi ra sao?</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. Nhiệt độ trung bình tháng lạnh càng giảm.</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>B. Nhiệt độ trung bình giảm dần.</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. Nhiệt độ trung bình tăng dần.</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>D. Nhiệt độ trung bình tháng nóng càng giảm.</w:t></w:r></w:p>
        <w:p><w:pPr><w:tabs><w:tab w:val="left" w:pos="2835"/></w:tabs></w:pPr><w:r><w:tab/><w:t>Bảng lượng mưa các tháng năm 2025</w:t></w:r></w:p>
        <w:p><w:r><w:t xml:space="preserve"> </w:t><w:tab/><w:tab/><w:tab/><w:tab/><w:tab/><w:tab/><w:tab/><w:tab/><w:tab/><w:tab/><w:tab/><w:t>(Đơn vị: mm)</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        let variants = MixingEngine.makeVariants(
            from: imported.drafts,
            startCode: 601,
            count: 1,
            keepPartOrder: true,
            rules: ["Phần I": 0]
        )

        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("clean-tabs.docx")
        try MixerExportService.exportTemplateDocx(
            sourceURL: sourceURL,
            variants: variants,
            info: ExamExportInfo(pageFitMode: .fit4A4Pages),
            to: outputURL
        )

        let docXML = try readEntry(from: outputURL, entry: "word/document.xml")
        let doc = try XMLDocument(xmlString: docXML, options: [])
        let bodyParagraphs = try doc.nodes(forXPath: "//*[local-name()='body']/*[local-name()='p']")

        for p in bodyParagraphs {
            let xml = p.xmlString
            let text = p.stringValue ?? ""
            let tabStops = try p.nodes(forXPath: "./*[local-name()='pPr']/*[local-name()='tabs']/*[local-name()='tab']")
            let runTabs = try p.nodes(forXPath: "./*[local-name()='r']/*[local-name()='tab']")

            // Every option paragraph must have runTabs strictly equal to custom tabStops count (never extra stray <w:tab/>)
            if text.contains("Hoàng Liên Sơn") || text.contains("vùng đất rộng lớn") || text.contains("tháng lạnh càng giảm") {
                XCTAssertEqual(runTabs.count, tabStops.count, "Mismatched tab stops vs run tabs in option: \(xml)")
            }
            // Stems & captions must not retain inherited <w:tabs> or leading stray <w:tab/>
            if text.contains("Câu 1:") || text.contains("Bảng lượng mưa") || text.contains("Đơn vị: mm") {
                XCTAssertEqual(tabStops.count, 0, "Stem/caption should not keep template tabStops: \(text)")
                XCTAssertEqual(runTabs.count, 0, "Stem/caption should not keep stray <w:tab/>: \(text)")
            }
            if text.contains("Đơn vị: mm") {
                XCTAssertTrue(xml.contains("w:val=\"right\""), "Multi-tab right note should use right alignment instead of 11 tabs")
            }
            // Long 45-char option (Câu 3 A) must wrap to 1 option per line (1 tab stop), not cram 2 columns
            if text.contains("tháng lạnh càng giảm") {
                XCTAssertEqual(tabStops.count, 1, "Long 45-char option should use single-column layout to prevent tab jump")
            }
        }
    }

    @MainActor
    func testExportTemplateDocxPreservesTuLuanPartWithoutPhanIVHeader() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Chọn đáp án đúng:</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. 1</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. 2</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. 3</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. 4</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. TỰ LUẬN</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Trình bày định luật bảo toàn năng lượng.</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 2)
        XCTAssertEqual(imported.drafts[1].part, "Phần IV")
        XCTAssertEqual(imported.drafts[1].type, .essay)

        let variants = MixingEngine.makeVariants(
            from: imported.drafts,
            startCode: 101,
            count: 1,
            keepPartOrder: true,
            rules: ["Phần I": 0, "Phần IV": 0]
        )
        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("tuluan.docx")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: ExamExportInfo(), to: outputURL)

        let docXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertNoThrow(try XMLDocument(xmlString: docXML, options: []))
        XCTAssertTrue(docXML.contains("Trình bày định luật bảo toàn năng lượng."))
    }

    @MainActor
    func testPartIIAssertionsWithDotDelimiterAreImportedShuffledAndCleanedOnExport() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN II. Câu trắc nghiệm đúng sai</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Đánh giá các phát biểu:</w:t></w:r></w:p>
        <w:p><w:r><w:t>a. Phát biểu sai một</w:t></w:r></w:p>
        <w:p><w:r><w:rPr><w:u w:val="single"/></w:rPr><w:t>b. Phát biểu đúng hai</w:t></w:r></w:p>
        <w:p><w:r><w:t>c. Phát biểu sai ba</w:t></w:r></w:p>
        <w:p><w:r><w:t>d. Phát biểu sai bốn</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 1)
        XCTAssertEqual(imported.drafts[0].type, .trueFalse)
        XCTAssertEqual(imported.drafts[0].answerText, "b")

        let variants = MixingEngine.makeVariants(
            from: imported.drafts,
            startCode: 201,
            count: 20,
            keepPartOrder: true,
            rules: ["Phần II": 3]
        )
        let shuffled = try XCTUnwrap(variants.first(where: { $0.questions[0].sourceAssertionIndices != [0, 1, 2, 3] }))
        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("tf-dot.docx")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: [shuffled], info: ExamExportInfo(), to: outputURL)

        let docXML = try readEntry(from: outputURL, entry: "word/document.xml")
        let doc = try XMLDocument(xmlString: docXML, options: [])
        XCTAssertFalse(docXML.contains("<w:u"))
        let bodyText = (try doc.nodes(forXPath: "//*[local-name()='body']/*[local-name()='p']"))
            .map { $0.stringValue ?? "" }
            .joined(separator: "\n")
        for assertion in shuffled.questions[0].assertions {
            XCTAssertTrue(bodyText.contains(assertion), "Missing assertion '\(assertion)' in exported XML")
        }
    }

    @MainActor
    func testStripQuestionLabelPreservesNormalWordsLikeBaiToanAndCauHoi() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN III. Trả lời ngắn</w:t></w:r></w:p>
        <w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>Bài toán chuyển động thẳng đều.</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. 10</w:t></w:r></w:p>
        <w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>Câu hỏi về lực ma sát trượt.</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. 20</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 2)

        let variants = MixingEngine.makeVariants(from: imported.drafts, startCode: 301, count: 1, keepPartOrder: true, rules: ["Phần III": 0])
        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("numpr-words.docx")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: ExamExportInfo(), to: outputURL)

        let docXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertTrue(docXML.contains("Bài toán chuyển động thẳng đều."))
        XCTAssertTrue(docXML.contains("Câu hỏi về lực ma sát trượt."))
    }

    @MainActor
    func testExportPackageWithReportProducesValidZipAndAllArtifacts() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Giá trị nào sau đây đúng?</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. 10</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>B. 20</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>C. 30</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>D. 40</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        let variants = MixingEngine.makeVariants(from: imported.drafts, startCode: 101, count: 2, keepPartOrder: true, rules: ["Phần I": 3])

        let outDir = try makeTempDir()
        let zipURL = outDir.appendingPathComponent("TNMaker.zip")
        let result = try MixerExportService.exportPackageWithReport(
            variants: variants,
            sourceName: "DeGoc.docx",
            sourceURL: sourceURL,
            info: ExamExportInfo(),
            asZip: true,
            to: zipURL
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.url.path))

        let extractedDir = outDir.appendingPathComponent("extracted", isDirectory: true)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", result.url.path, extractedDir.path]
        unzip.standardError = FileHandle.nullDevice
        try unzip.run()
        unzip.waitUntilExit()
        XCTAssertEqual(unzip.terminationStatus, 0)

        let files = try FileManager.default.contentsOfDirectory(atPath: extractedDir.path)
            .map { $0.precomposedStringWithCanonicalMapping }
        XCTAssertTrue(files.contains("Đề gộp tất cả các mã đề.docx"))
        XCTAssertTrue(files.contains("Mã đề 101.docx"))
        XCTAssertTrue(files.contains("Mã đề 102.docx"))
        XCTAssertTrue(files.contains("Đáp án.xlsx"))
        XCTAssertTrue(files.contains("QRCode_TNMaker.png"))
    }

    func testMixingEngineOptionAndAssertionLabelsRequireDelimiter() {
        XCTAssertNil(MixingEngine.optionLabel(in: "Biến thiên"))
        XCTAssertEqual(MixingEngine.optionLabel(in: "B. Biến thiên"), "B")
        XCTAssertNil(MixingEngine.assertionLabel(in: "đúng một phần"))
        XCTAssertEqual(MixingEngine.assertionLabel(in: "d) đúng một phần"), "d")
    }

    func testShortUnderlinedTrapWordDoesNotFalselyMarkOptionAsAnswer() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Kết luận nào đúng?</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. </w:t></w:r><w:r><w:rPr><w:color w:val="FF0000"/><w:u w:val="single"/></w:rPr><w:t>không</w:t></w:r><w:r><w:t> đổi giá trị</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. tăng</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. giảm</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. bằng không</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 1)
        XCTAssertEqual(imported.drafts[0].answerText, "")
    }

    @MainActor
    func testExportTemplateDocxPreservesStemOMMLWhenOnlyOptionsEdited() throws {
        let bodyXML = """
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Công thức </w:t></w:r><m:oMath><m:r><m:t>E=mc^2</m:t></m:r></m:oMath><w:r><w:t> biểu diễn gì?</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. Năng lượng</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. Động lượng</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. Lực</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. Gia tốc</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        var imported = try WordImportService.parse(url: sourceURL)
        XCTAssertEqual(imported.drafts.count, 1)

        imported.drafts[0].options = ["A. Năng lượng nghỉ", "B. Động lượng", "C. Lực", "D. Gia tốc"]
        imported.drafts[0].hasContentEdits = true
        imported.drafts[0].hasStemEdits = false

        let variants = MixingEngine.makeVariants(from: imported.drafts, startCode: 401, count: 1, keepPartOrder: true, rules: ["Phần I": 0])
        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("stem-omml-edited-options.docx")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: ExamExportInfo(), to: outputURL)

        let docXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertTrue(docXML.contains("<m:oMath><m:r><m:t>E=mc^2</m:t></m:r></m:oMath>"))
        XCTAssertTrue(docXML.contains("Năng lượng nghỉ"))
    }

    @MainActor
    func testReplacingHeaderFieldsHandlesMonThiAndPreservesPhutInBody() throws {
        let bodyXML = """
        <w:tbl>
            <w:tblGrid><w:gridCol w:w="5000"/><w:gridCol w:w="5000"/></w:tblGrid>
            <w:tr>
                <w:tc><w:p><w:r><w:t>TRƯỜNG A</w:t></w:r></w:p></w:tc>
                <w:tc><w:p><w:r><w:t>Môn thi: Lý</w:t><w:br/></w:r><w:r><w:t>Thời gian: 30 PHÚT</w:t></w:r></w:p></w:tc>
            </w:tr>
        </w:tbl>
        <w:p><w:r><w:t>PHẦN I. Trắc nghiệm</w:t></w:r></w:p>
        <w:p><w:r><w:t>Câu 1. Phút thứ nhất vật đi được 5 m.</w:t></w:r></w:p>
        <w:p><w:r><w:t>A. 5 m</w:t></w:r></w:p>
        <w:p><w:r><w:t>B. 10 m</w:t></w:r></w:p>
        <w:p><w:r><w:t>C. 15 m</w:t></w:r></w:p>
        <w:p><w:r><w:t>D. 20 m</w:t></w:r></w:p>
        """
        let sourceURL = try makeMinimalDocx(documentBodyXML: bodyXML, pagesCount: 1)
        let imported = try WordImportService.parse(url: sourceURL)
        let variants = MixingEngine.makeVariants(from: imported.drafts, startCode: 501, count: 1, keepPartOrder: true, rules: ["Phần I": 0])

        let outDir = try makeTempDir()
        let outputURL = outDir.appendingPathComponent("header-monthi.docx")
        let info = ExamExportInfo(title: "ĐỀ KIỂM TRA", school: "TRƯỜNG B", group: "", subject: "VẬT LÍ", grade: "12", academicYear: "2026 - 2027", durationMinutes: "45")
        try MixerExportService.exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: info, to: outputURL)

        let docXML = try readEntry(from: outputURL, entry: "word/document.xml")
        XCTAssertTrue(docXML.contains("MÔN: VẬT LÍ 12"))
        XCTAssertTrue(docXML.contains("Thời gian: 45 phút"))
        XCTAssertTrue(docXML.contains("Phút thứ nhất vật đi được 5 m."))
    }
}
