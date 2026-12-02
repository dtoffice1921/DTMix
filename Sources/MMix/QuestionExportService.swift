import AppKit
import Foundation

enum QuestionExportError: LocalizedError {
    case cannotCreatePackage
    case cannotWriteFile

    var errorDescription: String? {
        switch self {
        case .cannotCreatePackage: "Không thể tạo gói Word xuất ra."
        case .cannotWriteFile: "Không thể ghi file xuất ra."
        }
    }
}

@MainActor
struct QuestionExportService {
    static func exportDocx(question: Question, includeAnswerKey: Bool, to outputURL: URL) throws {
        let fileManager = FileManager.default
        let packageDirectory = fileManager.temporaryDirectory.appendingPathComponent("MMixDocx-\(UUID().uuidString)")
        try fileManager.createDirectory(at: packageDirectory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: packageDirectory.appendingPathComponent("word/_rels"), withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: packageDirectory) }
        if !question.mediaAssets.isEmpty {
            try fileManager.createDirectory(at: packageDirectory.appendingPathComponent("word/media"), withIntermediateDirectories: true)
        }

        let assets = question.mediaAssets.sorted { $0.orderIndex < $1.orderIndex }
        var mediaNames: [String] = []
        var usedMediaNames = Set<String>()
        for (idx, asset) in assets.enumerated() {
            let baseName = URL(fileURLWithPath: asset.relativePath).lastPathComponent
            let uniqueName = usedMediaNames.insert(baseName).inserted ? baseName : "asset-\(idx + 1)-\(baseName)"
            mediaNames.append(uniqueName)
        }

        let files: [String: String] = [
            "[Content_Types].xml": contentTypesXML,
            "_rels/.rels": rootRelationshipsXML,
            "word/document.xml": documentXML(for: question, includeAnswerKey: includeAnswerKey, mediaNames: mediaNames),
            "word/_rels/document.xml.rels": documentRelationshipsXML(for: mediaNames)
        ]

        for (relativePath, content) in files {
            let destination = packageDirectory.appendingPathComponent(relativePath)
            try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let data = content.data(using: .utf8) else { throw QuestionExportError.cannotCreatePackage }
            try data.write(to: destination, options: .atomic)
        }

        for (asset, fileName) in zip(assets, mediaNames) {
            let source = URL(fileURLWithPath: asset.relativePath)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            try fileManager.copyItem(at: source, to: packageDirectory.appendingPathComponent("word/media/\(fileName)"))
        }

        try? fileManager.removeItem(at: outputURL)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qr", outputURL.path, "."]
        zip.currentDirectoryURL = packageDirectory
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0, fileManager.fileExists(atPath: outputURL.path) else {
            throw QuestionExportError.cannotCreatePackage
        }
    }

    static func exportPDF(question: Question, includeAnswerKey: Bool, to outputURL: URL) throws {
        try writePaginatedPDF(attributedText(for: question, includeAnswerKey: includeAnswerKey), to: outputURL)
    }

    static func exportExamPDF(exam: Exam, variants: [[ExamQuestion]]? = nil, includeAnswerKey: Bool, to outputURL: URL) throws {
        let questions = variants?.first ?? exam.examQuestions.sorted { $0.position < $1.position }
        let content = NSMutableAttributedString(string: "\(exam.title)\nKhối \(exam.grade) · \(exam.academicYear)\n\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 14), .foregroundColor: NSColor.black])
        var currentPart = ""
        for (index, item) in questions.enumerated() {
            if item.partRawValue != currentPart {
                currentPart = item.partRawValue
                content.append(NSAttributedString(string: "\n\(currentPart)\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 13), .foregroundColor: NSColor.black]))
            }
            guard let question = item.question else { continue }
            let displayNumber = variants == nil ? item.position : (index + 1)
            content.append(NSAttributedString(string: "\(displayNumber). \(question.stem)\n", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.black]))
            for asset in question.mediaAssets.sorted(by: { $0.orderIndex < $1.orderIndex }) {
                if let image = NSImage(contentsOfFile: asset.relativePath) {
                    let attachment = NSTextAttachment()
                    attachment.image = image
                    content.append(NSAttributedString(attachment: attachment))
                    content.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
                }
            }
            switch question.type {
            case .multipleChoice:
                for option in question.options.sorted(by: { $0.orderIndex < $1.orderIndex }) {
                    let attrs: [NSAttributedString.Key: Any] = includeAnswerKey && option.isCorrect ? [.font: NSFont.systemFont(ofSize: 12), .underlineStyle: NSUnderlineStyle.single.rawValue] : [.font: NSFont.systemFont(ofSize: 12)]
                    content.append(NSAttributedString(string: "\(option.label). \(option.content)\n", attributes: attrs))
                }
            case .trueFalse:
                for assertion in question.assertions.sorted(by: { $0.orderIndex < $1.orderIndex }) {
                    let attrs: [NSAttributedString.Key: Any] = includeAnswerKey && assertion.isCorrect ? [.font: NSFont.systemFont(ofSize: 12), .underlineStyle: NSUnderlineStyle.single.rawValue] : [.font: NSFont.systemFont(ofSize: 12)]
                    content.append(NSAttributedString(string: "\(assertion.label)) \(assertion.content)\n", attributes: attrs))
                }
            case .shortAnswer:
                if includeAnswerKey, let answer = question.shortAnswer {
                    content.append(NSAttributedString(string: "Đáp án: \(answer.answerText)\n", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
                }
            case .essay:
                break
            }
            content.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 12)]))
        }
        try writePaginatedPDF(content, to: outputURL)
    }

    private static func writePaginatedPDF(_ attributedString: NSAttributedString, to outputURL: URL) throws {
        let printInfo = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        printInfo.paperSize = NSSize(width: 595, height: 842)
        printInfo.topMargin = 42
        printInfo.bottomMargin = 42
        printInfo.leftMargin = 42
        printInfo.rightMargin = 42
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic

        let contentWidth = max(200, printInfo.paperSize.width - printInfo.leftMargin - printInfo.rightMargin)
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: contentWidth, height: 100))
        textView.isEditable = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.drawsBackground = true
        textView.backgroundColor = .white
        textView.textContainerInset = .zero
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: contentWidth, height: .greatestFiniteMagnitude)
        textView.textStorage?.setAttributedString(attributedString)
        if let container = textView.textContainer {
            textView.layoutManager?.ensureLayout(for: container)
        }
        textView.sizeToFit()

        let pdfData = NSMutableData()
        let operation = NSPrintOperation.pdfOperation(with: textView, inside: textView.bounds, to: pdfData, printInfo: printInfo)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        guard operation.run(), pdfData.length > 0 else {
            throw QuestionExportError.cannotWriteFile
        }
        try (pdfData as Data).write(to: outputURL, options: .atomic)
    }

    static func exportExamDocx(exam: Exam, questions: [ExamQuestion]? = nil, includeAnswerKey: Bool, to outputURL: URL) throws {
        let fileManager = FileManager.default
        let packageDirectory = fileManager.temporaryDirectory.appendingPathComponent("MMixExamDocx-\(UUID().uuidString)")
        try fileManager.createDirectory(at: packageDirectory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: packageDirectory.appendingPathComponent("word/_rels"), withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: packageDirectory) }
        let ordered = questions ?? exam.examQuestions.sorted { $0.position < $1.position }
        var media: [(itemID: UUID, name: String, source: URL)] = []
        for (index, item) in ordered.enumerated() {
            guard let question = item.question else { continue }
            for asset in question.mediaAssets.sorted(by: { $0.orderIndex < $1.orderIndex }) {
                let source = URL(fileURLWithPath: asset.relativePath)
                if fileManager.fileExists(atPath: source.path) {
                    media.append((item.id, "q\(index + 1)-\(media.count)-\(source.lastPathComponent)", source))
                }
            }
        }
        if !media.isEmpty { try fileManager.createDirectory(at: packageDirectory.appendingPathComponent("word/media"), withIntermediateDirectories: true) }
        let xml = examDocumentXML(exam: exam, questions: ordered, includeAnswerKey: includeAnswerKey, media: media, preservePassedOrder: questions != nil)
        let files: [String: String] = [
            "[Content_Types].xml": contentTypesXML,
            "_rels/.rels": rootRelationshipsXML,
            "word/document.xml": xml,
            "word/_rels/document.xml.rels": examRelationshipsXML(media: media.map { ($0.name, $0.source) })
        ]
        for (path, content) in files {
            let destination = packageDirectory.appendingPathComponent(path)
            try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: destination, options: .atomic)
        }
        for item in media { try fileManager.copyItem(at: item.source, to: packageDirectory.appendingPathComponent("word/media/\(item.name)")) }
        try? fileManager.removeItem(at: outputURL)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qr", outputURL.path, "."]
        zip.currentDirectoryURL = packageDirectory
        try zip.run(); zip.waitUntilExit()
        guard zip.terminationStatus == 0, fileManager.fileExists(atPath: outputURL.path) else { throw QuestionExportError.cannotCreatePackage }
    }

    private static func examDocumentXML(exam: Exam, questions: [ExamQuestion], includeAnswerKey: Bool, media: [(itemID: UUID, name: String, source: URL)], preservePassedOrder: Bool) -> String {
        var body = [paragraph(text: exam.title), paragraph(text: "Khối \(exam.grade) · \(exam.academicYear)")]
        var currentPart = ""
        for (index, item) in questions.enumerated() {
            if item.partRawValue != currentPart { currentPart = item.partRawValue; body.append(paragraph(text: currentPart)) }
            guard let question = item.question else { continue }
            let displayNumber = preservePassedOrder ? (index + 1) : item.position
            body.append(paragraph(text: "\(displayNumber). \(question.stem)"))
            let questionMedia = media.filter { $0.itemID == item.id }
            for itemMedia in questionMedia {
                guard let mediaIndex = media.firstIndex(where: { $0.name == itemMedia.name }) else { continue }
                body.append(imageParagraph(fileName: itemMedia.name, relationshipID: "rId\(mediaIndex + 1)", drawingID: mediaIndex + 1))
            }
            switch question.type {
            case .multipleChoice:
                body += question.options.sorted { $0.orderIndex < $1.orderIndex }.map { paragraph(text: "\($0.label). \($0.content)", underline: includeAnswerKey && $0.isCorrect) }
            case .trueFalse:
                body += question.assertions.sorted { $0.orderIndex < $1.orderIndex }.map { paragraph(text: "\($0.label)) \($0.content)", underline: includeAnswerKey && $0.isCorrect) }
            case .shortAnswer:
                if includeAnswerKey, let answer = question.shortAnswer { body.append(paragraph(text: "Đáp án: \(answer.answerText)")) }
            case .essay:
                break
            }
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><w:body>\(body.joined())<w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\"/></w:sectPr></w:body></w:document>"
    }

    private static func examRelationshipsXML(media: [(name: String, source: URL)]) -> String {
        let entries = media.enumerated().map { index, item in "<Relationship Id=\"rId\(index + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"media/\(xmlEscape(item.name))\"/>" }.joined()
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\(entries)</Relationships>"
    }

    private static func documentXML(for question: Question, includeAnswerKey: Bool, mediaNames: [String]) -> String {
        var paragraphs: [String] = []
        paragraphs.append(paragraph(text: question.stem))
        for (index, fileName) in mediaNames.enumerated() {
            paragraphs.append(imageParagraph(fileName: fileName, relationshipID: "rId\(index + 1)", drawingID: index + 1))
        }

        switch question.type {
        case .multipleChoice:
            for option in question.options.sorted(by: { $0.orderIndex < $1.orderIndex }) {
                paragraphs.append(paragraph(text: "\(option.label). \(option.content)", underline: includeAnswerKey && option.isCorrect))
            }
        case .trueFalse:
            for assertion in question.assertions.sorted(by: { $0.orderIndex < $1.orderIndex }) {
                paragraphs.append(paragraph(text: "\(assertion.label)) \(assertion.content)", underline: includeAnswerKey && assertion.isCorrect))
            }
        case .shortAnswer:
            if includeAnswerKey, let answer = question.shortAnswer {
                paragraphs.append(paragraph(text: "Đáp án: \(answer.answerText)"))
            }
        case .essay:
            break
        }

        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><w:body>\(paragraphs.joined())<w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\"/></w:sectPr></w:body></w:document>"
    }

    private static func imageParagraph(fileName: String, relationshipID: String, drawingID: Int) -> String {
        let safeName = xmlEscape(fileName)
        return "<w:p><w:r><w:drawing><wp:inline><wp:extent cx=\"5486400\" cy=\"3000000\"/><wp:docPr id=\"\(drawingID)\" name=\"\(safeName)\"/><a:graphic><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic><pic:nvPicPr><pic:cNvPr id=\"\(drawingID)\" name=\"\(safeName)\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"\(relationshipID)\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"5486400\" cy=\"3000000\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>"
    }

    private static func paragraph(text: String, underline: Bool = false) -> String {
        let properties = underline ? "<w:rPr><w:u w:val=\"single\"/></w:rPr>" : ""
        return "<w:p><w:r>\(properties)<w:t xml:space=\"preserve\">\(xmlEscape(text))</w:t></w:r></w:p>"
    }

    private static func attributedText(for question: Question, includeAnswerKey: Bool) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let normal: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.black]
        result.append(NSAttributedString(string: question.stem + "\n\n", attributes: normal))
        for asset in question.mediaAssets.sorted(by: { $0.orderIndex < $1.orderIndex }) {
            if let image = NSImage(contentsOfFile: asset.relativePath) {
                let attachment = NSTextAttachment()
                attachment.image = image
                result.append(NSAttributedString(attachment: attachment))
                result.append(NSAttributedString(string: "\n\n", attributes: normal))
            }
        }
        switch question.type {
        case .multipleChoice:
            for option in question.options.sorted(by: { $0.orderIndex < $1.orderIndex }) {
                let attrs = includeAnswerKey && option.isCorrect ? normal.merging([.underlineStyle: NSUnderlineStyle.single.rawValue]) { _, new in new } : normal
                result.append(NSAttributedString(string: "\(option.label). \(option.content)\n\n", attributes: attrs))
            }
        case .trueFalse:
            for assertion in question.assertions.sorted(by: { $0.orderIndex < $1.orderIndex }) {
                let attrs = includeAnswerKey && assertion.isCorrect ? normal.merging([.underlineStyle: NSUnderlineStyle.single.rawValue]) { _, new in new } : normal
                result.append(NSAttributedString(string: "\(assertion.label)) \(assertion.content)\n\n", attributes: attrs))
            }
        case .shortAnswer:
            if includeAnswerKey, let answer = question.shortAnswer {
                result.append(NSAttributedString(string: "Đáp án: \(answer.answerText)", attributes: normal))
            }
        case .essay:
            break
        }
        return result
    }

    private static func xmlEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static let contentTypesXML = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Default Extension=\"png\" ContentType=\"image/png\"/><Default Extension=\"jpg\" ContentType=\"image/jpeg\"/><Default Extension=\"jpeg\" ContentType=\"image/jpeg\"/><Default Extension=\"gif\" ContentType=\"image/gif\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/></Types>"

    private static let rootRelationshipsXML = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>"

    private static func documentRelationshipsXML(for mediaNames: [String]) -> String {
        let relationships = mediaNames.enumerated().map { index, name in
            let fileName = xmlEscape(name)
            return "<Relationship Id=\"rId\(index + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"media/\(fileName)\"/>"
        }.joined()
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\(relationships)</Relationships>"
    }
}
