import Foundation

struct ImportedQuestionDraft: Identifiable {
    let id = UUID()
    var number: Int
    var part: String
    var type: QuestionType
    var stem: String
    var options: [String]
    var assertions: [String]
    var answerText: String
    var mediaFileNames: [String]

    var warning: String? {
        switch type {
        case .multipleChoice:
            if options.count != 4 { return "Cần kiểm tra số phương án" }
            return answerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Chưa có đáp án" : nil
        case .trueFalse:
            if assertions.count != 4 { return "Cần kiểm tra đủ bốn mệnh đề" }
            return answerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Chưa có đáp án" : nil
        case .shortAnswer:
            return answerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Chưa có đáp án" : nil
        case .essay:
            return nil
        }
    }
}

struct WordImportResult {
    var paragraphs: [String]
    var drafts: [ImportedQuestionDraft]
    var info: ImportedExamInfo
}

struct ImportedExamInfo {
    var school = ""
    var group = ""
    var title = ""
    var subject = ""
    var grade = ""
    var academicYear = ""
    var durationMinutes = ""
}

enum WordImportError: LocalizedError {
    case invalidDocument
    case missingDocumentXML
    case parserFailed

    var errorDescription: String? {
        switch self {
        case .invalidDocument: "File không phải là Word .docx hợp lệ."
        case .missingDocumentXML: "Không tìm thấy nội dung chính của file Word."
        case .parserFailed: "MMix không thể phân tích cấu trúc file Word này."
        }
    }
}

struct WordImportService {
    static func parse(url: URL) throws -> WordImportResult {
        let xmlData = try documentXML(from: url)
        let relationships = relationshipMap(from: (try? zipEntry(from: url, entry: "word/_rels/document.xml.rels")) ?? Data())
        let extractor = DocumentXMLTextExtractor()
        let parser = XMLParser(data: xmlData)
        parser.delegate = extractor
        guard parser.parse() else { throw WordImportError.parserFailed }

        let subParagraphs = splitIntoSubParagraphs(extracted: extractor.paragraphs)
        let paragraphs = subParagraphs.map(\.text)
        var drafts: [ImportedQuestionDraft] = []
        var currentPart = "Phần I"
        var currentPartIsEssay = false
        var currentDraft: ImportedQuestionDraft?
        var pendingMedia: [String] = []

        for extractedParagraph in subParagraphs {
            let paragraph = extractedParagraph.text
            let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            let paragraphMedia = mediaPaths(for: extractedParagraph.relationshipIDs, using: relationships)
            if text.isEmpty {
                if !paragraphMedia.isEmpty {
                    if currentDraft != nil {
                        currentDraft?.mediaFileNames.append(contentsOf: paragraphMedia)
                    } else {
                        pendingMedia.append(contentsOf: paragraphMedia)
                    }
                }
                continue
            }
            if let detected = detectPart(in: text) {
                if var draftToSave = currentDraft {
                    draftToSave.options = sortedOptions(draftToSave.options)
                    drafts.append(draftToSave)
                    currentDraft = nil
                }
                currentPart = detected.name
                currentPartIsEssay = detected.isEssay
                continue
            }

            if isPartInstruction(text) {
                if isEssayInstruction(text) {
                    currentPartIsEssay = true
                    if currentDraft == nil || (currentDraft?.options.isEmpty == true && currentDraft?.assertions.isEmpty == true) {
                        currentDraft?.type = .essay
                    }
                }
                continue
            }
            let lowercased = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)

            // 1. Explicit Vietnamese exam question prefix: “Câu 4:” or “Câu 4.”.
            let questionMatch = capture(pattern: "^(?:Câu|Question|Bài)\\s*(\\d+)(?:\\s*\\([^)]*\\))?\\s*[:：.]\\s*(.*)$", in: text, caseInsensitive: true)
            if let match = questionMatch, let number = Int(match[0]) {
                if var draftToSave = currentDraft {
                    draftToSave.options = sortedOptions(draftToSave.options)
                    drafts.append(draftToSave)
                }
                let type: QuestionType = currentPartIsEssay ? .essay : defaultQuestionType(for: currentPart, text: match[1], isEssay: currentPartIsEssay)
                currentDraft = ImportedQuestionDraft(number: number, part: currentPart, type: type, stem: match[1], options: [], assertions: [], answerText: "", mediaFileNames: pendingMedia + paragraphMedia)
                pendingMedia.removeAll()
                continue
            }

            // If current question or current part is essay (Tự luận):
            // All subsequent text (including sub-questions like a), b) etc.) belongs to the essay prompt!
            if currentDraft?.type == .essay || currentPartIsEssay {
                currentDraft?.mediaFileNames.append(contentsOf: paragraphMedia)
                if currentDraft == nil {
                    let nextNumber = drafts.filter { $0.part == currentPart }.count + 1
                    currentDraft = ImportedQuestionDraft(number: nextNumber, part: currentPart, type: .essay, stem: text, options: [], assertions: [], answerText: "", mediaFileNames: pendingMedia + paragraphMedia)
                    pendingMedia.removeAll()
                } else if currentDraft?.stem.isEmpty == true {
                    currentDraft?.stem = text
                } else {
                    currentDraft?.stem += "\n" + text
                }
                continue
            }

            // 2. If current question is short answer, handle answer patterns (e.g. "A. 3,5" or "40", "Đáp án: 400", "ĐÁP ÁN: 144") before MC detection
            if currentDraft?.type == .shortAnswer {
                let ansPattern = #"^(?:[A-D]\s*[:.]|(?:Đáp\s*án|ĐÁP\s*ÁN|DAP\s*AN|Đ/?A|DA|Key|KEY|KQ|Kết\s*quả|KẾT\s*QUẢ|Trả\s*lời|TRẢ\s*LỜI)\s*[:：.-]?)\s*(.*)$"#
                if let match = capture(pattern: ansPattern, in: text, caseInsensitive: true) {
                    let rawAns = match[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanAns = rawAns.trimmingCharacters(in: CharacterSet(charactersIn: ":：.- \t\n\r"))
                    if !cleanAns.isEmpty {
                        currentDraft?.answerText = cleanAns
                        continue
                    }
                }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if capture(pattern: "^-?\\d+(?:[,.]\\d+)?(?:\\s*[a-zA-Z%°/]+)?$", in: trimmed) != nil {
                    currentDraft?.answerText = trimmed
                    continue
                }
            }

            // Answer key line for Multiple Choice: "Đáp án: A" or "ĐÁP ÁN: B"
            if currentDraft?.type == .multipleChoice {
                let mcKeyPattern = #"^(?:Đáp\s*án|ĐÁP\s*ÁN|DAP\s*AN|Đ/?A|DA|Key|KEY)\s*[:：.]\s*([A-D])\b"#
                if let match = capture(pattern: mcKeyPattern, in: text, caseInsensitive: true) {
                    currentDraft?.answerText = match[0].uppercased()
                    continue
                }
            }

            // 3. Multiple choice options (single or inline A. ... B. ... C. ... D. ...)
            let mcOptions = extractMultipleChoiceOptions(from: text, markedTexts: extractedParagraph.markedTexts)
            let hasMCOptions = !mcOptions.isEmpty && (currentDraft?.type != .shortAnswer || mcOptions.count >= 3)
            if hasMCOptions {
                if currentDraft == nil {
                    let nextNumber = drafts.filter { $0.part == currentPart }.count + 1
                    currentDraft = ImportedQuestionDraft(number: nextNumber, part: currentPart, type: .multipleChoice, stem: "", options: [], assertions: [], answerText: "", mediaFileNames: pendingMedia + paragraphMedia)
                    pendingMedia.removeAll()
                }
                currentDraft?.type = .multipleChoice
                for opt in mcOptions {
                    currentDraft?.options.append(opt.fullOption)
                    if opt.isMarked {
                        currentDraft?.answerText = opt.label
                    }
                }
                if mcOptions.count == 1 && extractedParagraph.hasAnswerMark && currentDraft?.answerText.isEmpty == true {
                    currentDraft?.answerText = mcOptions[0].label
                }
                continue
            }

            // 4. True/false assertions (single or inline a) ... b) ...)
            let tfAssertions = extractTrueFalseAssertions(from: text, markedTexts: extractedParagraph.markedTexts)
            if !tfAssertions.isEmpty {
                if currentDraft == nil {
                    let nextNumber = drafts.filter { $0.part == currentPart }.count + 1
                    currentDraft = ImportedQuestionDraft(number: nextNumber, part: currentPart, type: .trueFalse, stem: "", options: [], assertions: [], answerText: "", mediaFileNames: pendingMedia + paragraphMedia)
                    pendingMedia.removeAll()
                }
                currentDraft?.type = .trueFalse
                for ass in tfAssertions {
                    currentDraft?.assertions.append(ass.fullAssertion)
                    if ass.isMarked {
                        let existing = currentDraft?.answerText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        currentDraft?.answerText = existing.isEmpty ? ass.label : existing + ", " + ass.label
                    }
                }
                continue
            }

            if currentDraft?.part.contains("Tự luận") == true {
                currentDraft?.stem += "\n" + text
                continue
            }
            if currentDraft?.type == .shortAnswer, let match = capture(pattern: "^([A-Z])\\.\\s*(.*)$", in: text) {
                currentDraft?.answerText = match[1].trimmingCharacters(in: .whitespacesAndNewlines)
                continue
            }
            if lowercased.hasPrefix("dap an:") || lowercased.hasPrefix("da:") || lowercased.hasPrefix("dap an la:") || lowercased.hasPrefix("huong dan:") || lowercased.hasPrefix("chon ") {
                if let colon = text.firstIndex(of: ":") {
                    currentDraft?.answerText = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if lowercased.hasPrefix("chon ") {
                    let ans = text.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                    currentDraft?.answerText = String(ans.prefix(1)).uppercased()
                }
                continue
            }

            if currentDraft?.type == .shortAnswer, currentDraft?.answerText.isEmpty == true, !extractedParagraph.markedTexts.isEmpty {
                if let val = extractedParagraph.markedTexts.first(where: {
                    let t = $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    return !t.isEmpty && !t.hasPrefix("Câu") && !t.hasPrefix("Question")
                }) {
                    currentDraft?.answerText = val.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }

            // 5. This is normal text (non-option).
            // If current question already has options or assertions, or this paragraph has auto-numbering (<w:numPr>),
            // this paragraph MUST be the start of the next question!
            let currentIsComplete = currentDraft != nil && (
                !currentDraft!.options.isEmpty ||
                !currentDraft!.assertions.isEmpty ||
                (currentDraft!.type == .shortAnswer && !currentDraft!.answerText.isEmpty)
            )

            if currentIsComplete || (extractedParagraph.hasNumPr && currentDraft != nil) {
                if var draftToSave = currentDraft {
                    draftToSave.options = sortedOptions(draftToSave.options)
                    drafts.append(draftToSave)
                }
                let nextNumber = drafts.filter { $0.part == currentPart }.count + 1
                let type: QuestionType = currentPartIsEssay ? .essay : defaultQuestionType(for: currentPart, text: text, isEssay: currentPartIsEssay)
                currentDraft = ImportedQuestionDraft(number: nextNumber, part: currentPart, type: type, stem: text, options: [], assertions: [], answerText: "", mediaFileNames: pendingMedia + paragraphMedia)
                pendingMedia.removeAll()
                continue
            }

            if currentDraft == nil {
                if !isHeaderParagraph(text, hasNumPr: extractedParagraph.hasNumPr) {
                    let nextNumber = drafts.filter { $0.part == currentPart }.count + 1
                    let type: QuestionType = currentPartIsEssay ? .essay : defaultQuestionType(for: currentPart, text: text, isEssay: currentPartIsEssay)
                    currentDraft = ImportedQuestionDraft(number: nextNumber, part: currentPart, type: type, stem: text, options: [], assertions: [], answerText: "", mediaFileNames: pendingMedia + paragraphMedia)
                    pendingMedia.removeAll()
                }
                continue
            }

            currentDraft?.mediaFileNames.append(contentsOf: paragraphMedia)
            if currentDraft?.stem.isEmpty == true {
                currentDraft?.stem = text
            } else {
                currentDraft?.stem += "\n" + text
            }
        }

        if var currentDraft {
            currentDraft.options = sortedOptions(currentDraft.options)
            drafts.append(currentDraft)
        }
        guard !paragraphs.isEmpty else { throw WordImportError.missingDocumentXML }
        var info = extractExamInfo(from: paragraphs)
        if info.grade.isEmpty,
           let match = capture(pattern: "(?i)(?:K|Lớp\\s*)(9|10|11|12)\\b", in: url.deletingPathExtension().lastPathComponent) {
            info.grade = match[0]
        }
        return WordImportResult(paragraphs: paragraphs, drafts: drafts, info: info)
    }

    private static func documentXML(from url: URL) throws -> Data {
        try zipEntry(from: url, entry: "word/document.xml")
    }

    private static func zipEntry(from url: URL, entry: String) throws -> Data {
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path, entry]
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, !data.isEmpty else { throw WordImportError.missingDocumentXML }
        return data
    }

    private static func relationshipMap(from data: Data) -> [String: String] {
        guard !data.isEmpty else { return [:] }
        let extractor = RelationshipExtractor()
        let parser = XMLParser(data: data)
        parser.delegate = extractor
        _ = parser.parse()
        return extractor.relationships
    }

    private static func mediaPaths(for relationshipIDs: [String], using relationships: [String: String]) -> [String] {
        relationshipIDs.compactMap { relationships[$0] }.map { target in
            target.hasPrefix("../") ? String(target.dropFirst(3)) : "word/\(target)"
        }
    }

    static func extractMedia(from url: URL, entries: [String], to directory: URL) throws -> [String] {
        guard !entries.isEmpty else { return [] }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var savedPaths: [String] = []
        for entry in Set(entries) {
            let data = try zipEntry(from: url, entry: entry)
            let fileName = URL(fileURLWithPath: entry).lastPathComponent
            let destination = directory.appendingPathComponent(fileName)
            try data.write(to: destination, options: .atomic)
            savedPaths.append(destination.path)
        }
        return savedPaths
    }

    static func defaultMediaDirectory(for sourceName: String) throws -> URL {
        let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let safeName = URL(fileURLWithPath: sourceName).deletingPathExtension().lastPathComponent
        return documents.appendingPathComponent("MMix Library/Media/Imports/\(safeName)-\(UUID().uuidString.prefix(6))")
    }

    private static func capture(pattern: String, in text: String, caseInsensitive: Bool = false) -> [String]? {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        return (1..<match.numberOfRanges).compactMap { index in
            let matchRange = match.range(at: index)
            guard let swiftRange = Range(matchRange, in: text) else { return nil }
            return String(text[swiftRange])
        }
    }

    private static func extractExamInfo(from paragraphs: [String]) -> ImportedExamInfo {
        let headerParagraphs = paragraphs.prefix { paragraph in
            !paragraph.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains("phan i")
        }
        let header = headerParagraphs.joined(separator: " ")
        let upper = header.uppercased()
        var info = ImportedExamInfo()
        let headerLines = headerParagraphs.flatMap { $0.components(separatedBy: .newlines) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        info.school = headerLines.first(where: { $0.uppercased().hasPrefix("TRƯỜNG") }) ?? ""
        info.group = headerLines.first(where: { $0.uppercased().hasPrefix("TỔ") }) ?? ""
        info.title = headerLines.first(where: { $0.uppercased().contains("ĐỀ KIỂM TRA") }) ?? ""
        if let match = capture(pattern: "(?i)NĂM\\s*HỌC\\s*[:：]?\\s*([0-9]{4}\\s*[-–]\\s*[0-9]{4})", in: header) { info.academicYear = match[0] }
        if let match = capture(pattern: "(?i)THỜI\\s*GIAN\\s*(?:LÀM\\s*BÀI)?\\s*[:：]?\\s*(\\d+)", in: header) { info.durationMinutes = match[0] }
        if let match = capture(pattern: "(?i)MÔN(?:\\s*HỌC)?\\s*[:：]?\\s*([^\\n]+?)(?=\\s+THỜI\\s*GIAN|$)", in: header) {
            info.subject = match[0].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if info.subject.isEmpty, let line = headerLines.first(where: { $0.uppercased().contains("MÔN") }) {
            info.subject = line.replacingOccurrences(of: "(?i)^MÔN(?: HỌC)?\\s*[:：]?\\s*", with: "", options: .regularExpression)
        }
        if let match = capture(pattern: "(?:LỚP\\s*)?(9|10|11|12)\\b", in: info.subject) { info.grade = match[0] }
        if info.grade.isEmpty, let match = capture(pattern: "(?:LỚP\\s*)?(9|10|11|12)\\b", in: upper) { info.grade = match[0] }
        return info
    }

    static func isReddishColor(_ val: String) -> Bool {
        let v = val.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if v == "red" || v == "darkred" || v == "crimson" || v == "magenta" || v == "tomato" { return true }
        if v.count == 6, let hex = UInt32(v, radix: 16) {
            let r = (hex >> 16) & 0xFF
            let g = (hex >> 8) & 0xFF
            let b = hex & 0xFF
            return r > 120 && (r > g + 25) && (r > b + 25)
        }
        return false
    }

    private static func splitIntoSubParagraphs(extracted: [DocumentXMLTextExtractor.ExtractedParagraph]) -> [DocumentXMLTextExtractor.ExtractedParagraph] {
        var result: [DocumentXMLTextExtractor.ExtractedParagraph] = []
        let questionStartPattern = #"(?:^|[\n\r]|(?<=[.?!:;])\s+)(?=(?:Câu|Question)\s+\d+\s*[:：.])"#
        guard let regex = try? NSRegularExpression(pattern: questionStartPattern, options: []) else {
            return extracted
        }

        for p in extracted {
            let text = p.text
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = regex.matches(in: text, range: nsRange)
            var splitPoints: [String.Index] = []
            for match in matches {
                if let range = Range(match.range, in: text) {
                    if range.upperBound > text.startIndex && range.upperBound < text.endIndex {
                        splitPoints.append(range.upperBound)
                    }
                }
            }
            if !splitPoints.isEmpty {
                var prevIndex = text.startIndex
                for nextIdx in splitPoints {
                    let chunk = String(text[prevIndex..<nextIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !chunk.isEmpty {
                        result.append(DocumentXMLTextExtractor.ExtractedParagraph(
                            text: chunk,
                            relationshipIDs: p.relationshipIDs,
                            underlinedTexts: p.underlinedTexts,
                            hasAnswerMark: p.hasAnswerMark,
                            markedTexts: p.markedTexts,
                            hasNumPr: p.hasNumPr
                        ))
                    }
                    prevIndex = nextIdx
                }
                let lastChunk = String(text[prevIndex..<text.endIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !lastChunk.isEmpty {
                    result.append(DocumentXMLTextExtractor.ExtractedParagraph(
                        text: lastChunk,
                        relationshipIDs: p.relationshipIDs,
                        underlinedTexts: p.underlinedTexts,
                        hasAnswerMark: p.hasAnswerMark,
                        markedTexts: p.markedTexts,
                        hasNumPr: p.hasNumPr
                    ))
                }
            } else if text.contains("\n") {
                let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                if lines.count > 1 {
                    for line in lines {
                        result.append(DocumentXMLTextExtractor.ExtractedParagraph(
                            text: line,
                            relationshipIDs: p.relationshipIDs,
                            underlinedTexts: p.underlinedTexts,
                            hasAnswerMark: p.hasAnswerMark,
                            markedTexts: p.markedTexts,
                            hasNumPr: p.hasNumPr
                        ))
                    }
                } else {
                    result.append(p)
                }
            } else {
                result.append(p)
            }
        }
        return result
    }

    static func isEssayInstruction(_ text: String) -> Bool {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        return folded.contains("tu luan") || folded.contains("loi giai") || folded.contains("bai giai")
    }

    static func detectPart(in text: String) -> (name: String, isEssay: Bool)? {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).trimmingCharacters(in: .whitespacesAndNewlines)
        let isEssay = folded.contains("tu luan") || folded.contains("loi giai")
        let pattern = #"(?:^|[\s\n\t]+)phan\s*([1-4]|iv|iii|ii|i)\b"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: folded, range: NSRange(folded.startIndex..<folded.endIndex, in: folded)),
           let range = Range(match.range(at: 1), in: folded) {
            let token = String(folded[range]).lowercased()
            let name: String
            switch token {
            case "1", "i": name = "Phần I"
            case "2", "ii": name = "Phần II"
            case "3", "iii": name = "Phần III"
            case "4", "iv": name = "Phần IV"
            default: return nil
            }
            return (name, isEssay)
        }
        if isEssay {
            return ("Phần IV", true)
        }
        return nil
    }

    static func isPartInstruction(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.range(of: #"^(?:Câu|Question|Bài)\s*\d+\s*[:：.]"#, options: .regularExpression) != nil {
            return false
        }
        if trimmed.range(of: #"^[A-Da-d]\s*[\):.]"#, options: .regularExpression) != nil {
            return false
        }
        let folded = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "đ", with: "d")
        let patterns = [
            "thi sinh tra loi",
            "hoc sinh tra loi",
            "tra loi tu cau",
            "tu cau 1 den",
            "tu cau 1 den cau",
            "thi sinh trinh bay",
            "hoc sinh trinh bay",
            "trinh bay loi giai",
            "trinh bay chi tiet",
            "trinh bay chi tiet loi giai",
            "trinh bay",
            "loi giai",
            "ghi cong thuc",
            "cong thuc va don vi",
            "don vi thich hop",
            "trong moi y a",
            "trong moi y a), b)",
            "trong moi y a, b",
            "trong moi y",
            "chon dung hoac sai",
            "chon dung/sai",
            "dung hoac sai",
            "moi cau hoi thi sinh chi chon",
            "thi sinh chi chon mot phuong an",
            "chi chon mot phuong an",
            "chon mot phuong an",
            "thi sinh dien dap an",
            "thi sinh ghi dap an",
            "thi sinh dien",
            "thi sinh ghi",
            "thi sinh chon",
            "hoc sinh chon",
            "dien dap an",
            "ghi dap an",
            "dien ket qua",
            "ghi ket qua",
            "huong dan lam bai",
            "huong dan thi sinh",
            "phieu tra loi",
            "phieu tra loi trac nghiem",
            "cac cau hoi sau",
            "cac cau hoi sau day",
            "loi giai cac cau hoi",
            "luu y",
            "chu y"
        ]
        return patterns.contains { folded.contains($0) }
    }

    static func defaultQuestionType(for part: String, text: String = "", isEssay: Bool = false) -> QuestionType {
        if isEssay { return .essay }
        let folded = part.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        if folded.contains("tu luan") { return .essay }
        let foldedText = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        if foldedText.contains("tu luan") { return .essay }
        switch part {
        case "Phần I":
            return .multipleChoice
        case "Phần II":
            return .trueFalse
        case "Phần III":
            return .shortAnswer
        case "Phần IV":
            return .essay
        default:
            return .multipleChoice
        }
    }

    private static func isHeaderParagraph(_ text: String, hasNumPr: Bool = false) -> Bool {
        if hasNumPr { return false }
        if isPartInstruction(text) { return true }
        if detectPart(in: text) != nil { return true }
        let upper = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).uppercased()
        let prefixes = [
            "TRUONG ", "SO GD", "PHONG GD", "DE THI", "DE KIEM TRA", "NAM HOC",
            "MON HOC", "MON:", "THOI GIAN", "HO VA TEN", "SO BAO DANH", "MA DE",
            "HOC KY", "HK1", "HK2", "BANG DAP AN", "HUONG DAN CHAM"
        ]
        return prefixes.contains { upper.contains($0) }
    }

    static func isPrecededByDegreeOrUnit(in text: String, before index: String.Index) -> Bool {
        var cursor = index
        while cursor > text.startIndex {
            let prev = text.index(before: cursor)
            if text[prev].isWhitespace {
                cursor = prev
            } else {
                break
            }
        }
        guard cursor > text.startIndex else { return false }
        let charBefore = text[text.index(before: cursor)]
        if "°º℃℉0123456789".contains(charBefore) {
            return true
        }
        let prefix = text[..<cursor]
        let lower = prefix.lowercased()
        if lower.hasSuffix("độ") || lower.hasSuffix("do") {
            return true
        }
        return false
    }

    private static func sortedOptions(_ options: [String]) -> [String] {
        guard !options.isEmpty else { return [] }
        let order: [String: Int] = ["A": 0, "B": 1, "C": 2, "D": 3, "E": 4]

        var byLabel: [String: String] = [:]
        for opt in options {
            let trimmed = opt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let first = trimmed.first else { continue }
            let lbl = String(first).uppercased()
            guard order.keys.contains(lbl) else { continue }
            if let existing = byLabel[lbl] {
                if existing.contains("[Công thức]") || existing.count < opt.count {
                    byLabel[lbl] = opt
                }
            } else {
                byLabel[lbl] = opt
            }
        }

        return byLabel.values.sorted { o1, o2 in
            let k1 = String(o1.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased()
            let k2 = String(o2.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)).uppercased()
            return (order[k1] ?? 99) < (order[k2] ?? 99)
        }
    }

    static func extractMultipleChoiceOptions(from text: String, markedTexts: [String]) -> [(label: String, fullOption: String, isMarked: Bool)] {
        let textStripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard textStripped.range(of: #"^[A-D]\s*[:.]"#, options: .regularExpression) != nil else {
            return []
        }

        let labelPattern = #"(?:^|[\s\t\n]+|(?<=[;)\],]))([A-D])\s*[:.]"#
        guard let labelRegex = try? NSRegularExpression(pattern: labelPattern) else { return [] }
        let nsRange = NSRange(textStripped.startIndex..<textStripped.endIndex, in: textStripped)
        let matches = labelRegex.matches(in: textStripped, range: nsRange)

        var validMatches: [(label: String, range: Range<String.Index>)] = []
        var lastLabelChar: Character?

        for match in matches {
            guard let fullRange = Range(match.range, in: textStripped),
                  let labelRange = Range(match.range(at: 1), in: textStripped) else { continue }
            let lbl = String(textStripped[labelRange]).uppercased()
            guard let char = lbl.first else { continue }

            if validMatches.isEmpty {
                if fullRange.lowerBound == textStripped.startIndex || textStripped[..<fullRange.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    validMatches.append((lbl, fullRange))
                    lastLabelChar = char
                }
            } else if let lastChar = lastLabelChar, char > lastChar {
                if isPrecededByDegreeOrUnit(in: textStripped, before: fullRange.lowerBound) {
                    continue
                }
                validMatches.append((lbl, fullRange))
                lastLabelChar = char
            }
        }

        guard !validMatches.isEmpty else { return [] }

        var results: [(label: String, fullOption: String, isMarked: Bool)] = []
        for i in 0..<validMatches.count {
            let item = validMatches[i]
            let lbl = item.label
            let contentStart = item.range.upperBound
            let contentEnd = (i + 1 < validMatches.count) ? validMatches[i + 1].range.lowerBound : textStripped.endIndex
            let rawContent = String(textStripped[contentStart..<contentEnd]).trimmingCharacters(in: .whitespacesAndNewlines)

            let meaningful = rawContent.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n.,;:"))
            if i > 0 && meaningful.isEmpty {
                continue
            }

            let content = rawContent.isEmpty ? "[Công thức]" : rawContent
            let fullOption = "\(lbl). \(content)"

            let isMarked = markedTexts.contains(where: { marked in
                let m = marked.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !m.isEmpty else { return false }
                let upperM = m.uppercased()
                return upperM == lbl || upperM == "\(lbl)." || upperM == "\(lbl). " || fullOption.uppercased().contains(upperM) || (!rawContent.isEmpty && upperM.contains(rawContent.uppercased()))
            })
            results.append((lbl, fullOption, isMarked))
        }
        return results
    }

    static func extractTrueFalseAssertions(from text: String, markedTexts: [String]) -> [(label: String, fullAssertion: String, isMarked: Bool)] {
        let textStripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard textStripped.range(of: #"^[a-d]\s*[\):.]"#, options: .regularExpression) != nil else {
            return []
        }

        let labelPattern = #"(?:^|[\s\t\n]+|(?<=[;)\],]))([a-d])\s*[\):.]"#
        guard let labelRegex = try? NSRegularExpression(pattern: labelPattern, options: [.caseInsensitive]) else { return [] }
        let nsRange = NSRange(textStripped.startIndex..<textStripped.endIndex, in: textStripped)
        let matches = labelRegex.matches(in: textStripped, range: nsRange)

        var validMatches: [(label: String, range: Range<String.Index>)] = []
        var lastLabelChar: Character?

        for match in matches {
            guard let fullRange = Range(match.range, in: textStripped),
                  let labelRange = Range(match.range(at: 1), in: textStripped) else { continue }
            let lbl = String(textStripped[labelRange]).lowercased()
            guard let char = lbl.first else { continue }

            if validMatches.isEmpty {
                if fullRange.lowerBound == textStripped.startIndex || textStripped[..<fullRange.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    validMatches.append((lbl, fullRange))
                    lastLabelChar = char
                }
            } else if let lastChar = lastLabelChar, char > lastChar {
                if isPrecededByDegreeOrUnit(in: textStripped, before: fullRange.lowerBound) {
                    continue
                }
                validMatches.append((lbl, fullRange))
                lastLabelChar = char
            }
        }

        guard !validMatches.isEmpty else { return [] }

        var results: [(label: String, fullAssertion: String, isMarked: Bool)] = []
        for i in 0..<validMatches.count {
            let item = validMatches[i]
            let lbl = item.label
            let contentStart = item.range.upperBound
            let contentEnd = (i + 1 < validMatches.count) ? validMatches[i + 1].range.lowerBound : textStripped.endIndex
            let rawContent = String(textStripped[contentStart..<contentEnd]).trimmingCharacters(in: .whitespacesAndNewlines)

            let meaningful = rawContent.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n.,;:"))
            if i > 0 && meaningful.isEmpty {
                continue
            }

            let content = rawContent.isEmpty ? "[Công thức]" : rawContent
            let fullAssertion = "\(lbl)) \(content)"

            let isMarked = markedTexts.contains(where: { marked in
                let m = marked.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !m.isEmpty else { return false }
                let lowerM = m.lowercased()
                return lowerM == lbl || lowerM == "\(lbl))" || fullAssertion.lowercased().contains(lowerM) || (!rawContent.isEmpty && lowerM.contains(rawContent.lowercased()))
            })
            results.append((lbl, fullAssertion, isMarked))
        }
        return results
    }
}

private final class DocumentXMLTextExtractor: NSObject, XMLParserDelegate {
    struct ExtractedParagraph {
        var text: String
        var relationshipIDs: [String]
        var underlinedTexts: [String]
        var hasAnswerMark: Bool
        var markedTexts: [String]
        var hasNumPr: Bool = false
    }

    var paragraphs: [ExtractedParagraph] = []
    private var paragraphText = ""
    private var textBuffer = ""
    private var paragraphRelationshipIDs: [String] = []
    private var paragraphUnderlinedTexts: [String] = []
    private var paragraphMarkedTexts: [String] = []
    private var paragraphHasAnswerMark = false
    private var paragraphHasNumPr = false
    private var currentRunIsUnderlined = false
    private var currentRunIsRed = false
    private var currentRunIsHighlighted = false

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "w:p" {
            paragraphText = ""
            paragraphRelationshipIDs = []
            paragraphUnderlinedTexts = []
            paragraphMarkedTexts = []
            paragraphHasAnswerMark = false
            paragraphHasNumPr = false
        }
        if elementName == "w:numPr" {
            paragraphHasNumPr = true
        }
        if elementName == "w:r" {
            currentRunIsUnderlined = false
            currentRunIsRed = false
            currentRunIsHighlighted = false
        }
        if elementName == "m:num" { paragraphText += "(" }
        if elementName == "m:den" { paragraphText += ")/(" }
        if elementName == "m:sub" { paragraphText += "_{" }
        if elementName == "m:sup" { paragraphText += "^{" }
        if elementName == "w:object" || elementName == "w:drawing" { paragraphText += " [Công thức] " }
        if elementName == "m:oMath" { paragraphText += " " }
        if elementName == "w:u" {
            let val = attributeDict["w:val"]?.lowercased() ?? "single"
            if val != "none" {
                currentRunIsUnderlined = true
                paragraphHasAnswerMark = true
            }
        }
        if elementName == "w:color", let value = attributeDict["w:val"] {
            let lower = value.lowercased()
            if WordImportService.isReddishColor(lower) {
                currentRunIsRed = true
                paragraphHasAnswerMark = true
            } else if lower != "auto" && lower != "000000" {
                paragraphHasAnswerMark = true
            }
        }
        if elementName == "w:highlight", let val = attributeDict["w:val"]?.lowercased(), val != "none" {
            currentRunIsHighlighted = true
            paragraphHasAnswerMark = true
        }
        if elementName == "w:t" || elementName == "m:t" { textBuffer = "" }
        if elementName == "a:blip", let relationshipID = attributeDict["r:embed"] {
            paragraphRelationshipIDs.append(relationshipID)
        }
        if elementName == "v:imagedata", let relationshipID = attributeDict["r:id"] {
            paragraphRelationshipIDs.append(relationshipID)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "w:t" || elementName == "m:t" {
            let runText = textBuffer
            paragraphText += runText
            if currentRunIsUnderlined, !runText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                paragraphUnderlinedTexts.append(runText)
            }
            if (currentRunIsUnderlined || currentRunIsRed || currentRunIsHighlighted), !runText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                paragraphMarkedTexts.append(runText)
            }
        }
        if elementName == "m:den" { paragraphText += ")" }
        if elementName == "m:sub" || elementName == "m:sup" { paragraphText += "}" }
        if elementName == "w:p" {
            let text = paragraphText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty || !paragraphRelationshipIDs.isEmpty {
                paragraphs.append(ExtractedParagraph(
                    text: text,
                    relationshipIDs: paragraphRelationshipIDs,
                    underlinedTexts: paragraphUnderlinedTexts,
                    hasAnswerMark: paragraphHasAnswerMark,
                    markedTexts: paragraphMarkedTexts,
                    hasNumPr: paragraphHasNumPr
                ))
            }
            paragraphText = ""
            paragraphRelationshipIDs = []
            paragraphUnderlinedTexts = []
            paragraphMarkedTexts = []
            paragraphHasAnswerMark = false
            paragraphHasNumPr = false
        }
        if elementName == "w:br" { paragraphText += "\n" }
        if elementName == "w:tab" { paragraphText += "\t" }
    }
}

extension ImportedQuestionDraft {
    var hasMultipleQuestions: Bool {
        let pattern = #"(?:^|[\n\r]|(?<=[.?!:;])\s+)(?:Câu|Question)\s+(\d+)\s*[:：.]"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return false }
        let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
        return regex.firstMatch(in: stem, range: range) != nil
    }

    func splitIfMultiple() -> (ImportedQuestionDraft, ImportedQuestionDraft)? {
        let pattern = #"(?:^|[\n\r]|(?<=[.?!:;])\s+)(?:Câu|Question)\s+(\d+)\s*[:：.]\s*(.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
        let nsRange = NSRange(stem.startIndex..<stem.endIndex, in: stem)
        guard let match = regex.firstMatch(in: stem, range: nsRange),
              let fullRange = Range(match.range, in: stem),
              let numRange = Range(match.range(at: 1), in: stem),
              let remainingRange = Range(match.range(at: 2), in: stem) else { return nil }
        let secondNum = Int(stem[numRange]) ?? (self.number + 1)
        let firstStem = String(stem[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let secondStem = String(stem[remainingRange]).trimmingCharacters(in: .whitespacesAndNewlines)

        var q1 = self
        q1.stem = firstStem
        if q1.type == .shortAnswer {
            q1.answerText = ""
        }

        let q2 = ImportedQuestionDraft(
            number: secondNum,
            part: self.part,
            type: self.type,
            stem: secondStem,
            options: [],
            assertions: [],
            answerText: self.answerText,
            mediaFileNames: []
        )
        return (q1, q2)
    }
}

private final class RelationshipExtractor: NSObject, XMLParserDelegate {
    var relationships: [String: String] = [:]

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        guard elementName == "Relationship", let id = attributeDict["Id"], let target = attributeDict["Target"] else { return }
        relationships[id] = target
    }
}
