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
    var sourcePart: String = ""
    var sourceOrderInPart: Int = -1
    var hasContentEdits: Bool = false
    var hasStemEdits: Bool = false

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
    private static let questionPrefixRegex = try? NSRegularExpression(pattern: "^(?:Câu|Question|Bài)\\s*(\\d+)(?:\\s*\\([^)]*\\))?\\s*[:：.]\\s*(.*)$", options: [.caseInsensitive])
    private static let shortAnswerExplicitRegex = try? NSRegularExpression(pattern: #"^(?:[A-D]\s*[:.]|(?:Đáp\s*án(?:\s*đúng)?|ĐÁP\s*ÁN(?:\s*ĐÚNG)?|DAP\s*AN(?:\s*DUNG)?|Đ/?A|DA|Key|KEY|KQ|Kết\s*quả|KẾT\s*QUẢ|Trả\s*lời|TRẢ\s*LỜI)\s*[:：.-]?)\s*(.*)$"#, options: [.caseInsensitive])
    private static let shortAnswerNumericRegex = try? NSRegularExpression(pattern: "^-?\\d+(?:[,.]\\d+)?(?:\\s*[a-zA-Z%°/]+)?$")
    private static let mcKeyRegex = try? NSRegularExpression(pattern: #"^(?:Đáp\s*án(?:\s*đúng)?|ĐÁP\s*ÁN(?:\s*ĐÚNG)?|DAP\s*AN(?:\s*DUNG)?|Đ/?A|DA|Key|KEY|KQ|Chọn)\s*[:：.\-]?\s*(?:là\s+)?([A-D])\b"#, options: [.caseInsensitive])
    private static let shortAnswerUpperPrefixRegex = try? NSRegularExpression(pattern: "^([A-Z])\\.\\s*(.*)$")
    private static let filenameGradeRegex = try? NSRegularExpression(pattern: "(?i)(?:K|Lớp\\s*)(9|10|11|12)\\b")
    private static let academicYearRegex = try? NSRegularExpression(pattern: "(?i)NĂM\\s*HỌC\\s*[:：]?\\s*([0-9]{4}\\s*[-–]\\s*[0-9]{4})")
    private static let durationRegex = try? NSRegularExpression(pattern: "(?i)THỜI\\s*GIAN\\s*(?:LÀM\\s*BÀI)?\\s*[:：]?\\s*(\\d+)")
    private static let subjectRegex = try? NSRegularExpression(pattern: "(?i)MÔN(?:\\s*HỌC)?\\s*[:：]?\\s*([^\\n]+?)(?=\\s+THỜI\\s*GIAN|$)")
    private static let gradeRegex = try? NSRegularExpression(pattern: "(?:LỚP\\s*)?(9|10|11|12)\\b")
    private static let questionSplitRegex = try? NSRegularExpression(pattern: #"(?:^|[\n\r]|(?<=[.?!:;])\s+)(?=(?:Câu|Question|Bài)\s+\d+\s*[:：.])"#)
    private static let partDetectRegex = try? NSRegularExpression(pattern: #"^(?:[ivx0-9a-d]+\s*[.)]\s*)?phan\s*([1-4]|iv|iii|ii|i)\b"#, options: [.caseInsensitive])
    private static let mcLabelRegex = try? NSRegularExpression(pattern: #"(?:^|[\s\t\n]+|(?<=[;)\],])|(?<=\p{Ll}\.))([A-D])\s*[:.]"#)
    private static let tfLabelAllowDotRegex = try? NSRegularExpression(pattern: #"(?:^|[\s\t\n]+|(?<=[;)\],]))([a-d])\s*[\):.]"#, options: [.caseInsensitive])
    private static let tfLabelNoDotRegex = try? NSRegularExpression(pattern: #"(?:^|[\s\t\n]+|(?<=[;)\],]))([a-d])\s*[\):]"#, options: [.caseInsensitive])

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
        var partQuestionCounts: [String: Int] = [:]
        var sourcePartCounts: [String: Int] = [:]
        var currentPart = "Phần I"
        var currentPartIsEssay = false
        var currentDraft: ImportedQuestionDraft?
        var pendingMedia: [String] = []

        func appendDraft(_ draftToAppend: ImportedQuestionDraft) {
            var updated = draftToAppend
            updated.options = sortedOptions(updated.options)
            drafts.append(updated)
            partQuestionCounts[updated.part, default: 0] += 1
            sourcePartCounts[updated.sourcePart, default: 0] += 1
        }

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

            // 1. Check explicit question prefix FIRST so stems mentioning "phần I" or "lời giải" aren't swallowed as part headers.
            if let match = capture(regex: questionPrefixRegex, in: text), let number = Int(match[0]) {
                if let draftToSave = currentDraft {
                    appendDraft(draftToSave)
                }
                let orderInPart = sourcePartCounts[currentPart, default: 0]
                let type: QuestionType = currentPartIsEssay ? .essay : defaultQuestionType(for: currentPart, text: match[1], isEssay: currentPartIsEssay)
                currentDraft = ImportedQuestionDraft(
                    number: number,
                    part: currentPart,
                    type: type,
                    stem: match[1],
                    options: [],
                    assertions: [],
                    answerText: "",
                    mediaFileNames: pendingMedia + paragraphMedia,
                    sourcePart: currentPart,
                    sourceOrderInPart: orderInPart,
                    hasContentEdits: extractedParagraph.wasInlineSplit,
                    hasStemEdits: extractedParagraph.wasInlineSplit
                )
                pendingMedia.removeAll()
                continue
            }

            if let detected = detectPart(in: text) {
                if let draftToSave = currentDraft {
                    appendDraft(draftToSave)
                    currentDraft = nil
                }
                currentPart = detected.name
                currentPartIsEssay = detected.isEssay
                continue
            }

            if isPartInstruction(text, hasActiveQuestion: currentDraft != nil) {
                if isEssayInstruction(text) && currentDraft == nil {
                    currentPartIsEssay = true
                } else if isEssayInstruction(text), currentDraft?.options.isEmpty == true && currentDraft?.assertions.isEmpty == true {
                    currentPartIsEssay = true
                    currentDraft?.type = .essay
                }
                continue
            }
            let lowercased = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)

            // If current question or current part is essay (Tự luận):
            // All subsequent text (including sub-questions like a), b) etc.) belongs to the essay prompt!
            if currentDraft?.type == .essay || currentPartIsEssay {
                currentDraft?.mediaFileNames.append(contentsOf: paragraphMedia)
                if currentDraft == nil {
                    let nextNumber = partQuestionCounts[currentPart, default: 0] + 1
                    let orderInPart = sourcePartCounts[currentPart, default: 0]
                    currentDraft = ImportedQuestionDraft(
                        number: nextNumber,
                        part: currentPart,
                        type: .essay,
                        stem: text,
                        options: [],
                        assertions: [],
                        answerText: "",
                        mediaFileNames: pendingMedia + paragraphMedia,
                        sourcePart: currentPart,
                        sourceOrderInPart: orderInPart,
                        hasContentEdits: extractedParagraph.wasInlineSplit,
                        hasStemEdits: extractedParagraph.wasInlineSplit
                    )
                    pendingMedia.removeAll()
                } else {
                    if extractedParagraph.wasInlineSplit {
                        currentDraft?.hasContentEdits = true
                        currentDraft?.hasStemEdits = true
                    }
                    if currentDraft?.stem.isEmpty == true {
                        currentDraft?.stem = text
                    } else {
                        currentDraft?.stem += "\n" + text
                    }
                }
                continue
            }

            // 2. If current question is short answer, handle explicit answer patterns (e.g. "A. 3,5", "Đáp án: 400") before MC detection
            if currentDraft?.type == .shortAnswer {
                if let match = capture(regex: shortAnswerExplicitRegex, in: text) {
                    let rawAns = match[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanAns = rawAns.trimmingCharacters(in: CharacterSet(charactersIn: ":：.- \t\n\r"))
                    if !cleanAns.isEmpty {
                        currentDraft?.answerText = cleanAns
                        continue
                    }
                }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if extractedParagraph.hasAnswerMark,
                   capture(regex: shortAnswerNumericRegex, in: trimmed) != nil {
                    currentDraft?.answerText = trimmed
                    continue
                }
            }

            // Answer key line for Multiple Choice: "Đáp án: A", "Đáp án đúng: B", "ĐA: C", "Chọn D"
            if currentDraft?.type == .multipleChoice {
                if let match = capture(regex: mcKeyRegex, in: text) {
                    currentDraft?.answerText = match[0].uppercased()
                    continue
                }
            }

            // 3. Multiple choice options (single or inline A. ... B. ... C. ... D. ...)
            let mcOptions = extractMultipleChoiceOptions(from: text, markedTexts: extractedParagraph.markedTexts)
            let hasMCOptions = !mcOptions.isEmpty && (currentDraft?.type != .shortAnswer || mcOptions.count >= 3)
            if hasMCOptions {
                if currentDraft == nil {
                    let nextNumber = partQuestionCounts[currentPart, default: 0] + 1
                    let orderInPart = sourcePartCounts[currentPart, default: 0]
                    currentDraft = ImportedQuestionDraft(
                        number: nextNumber,
                        part: currentPart,
                        type: .multipleChoice,
                        stem: "",
                        options: [],
                        assertions: [],
                        answerText: "",
                        mediaFileNames: pendingMedia + paragraphMedia,
                        sourcePart: currentPart,
                        sourceOrderInPart: orderInPart,
                        hasContentEdits: extractedParagraph.wasInlineSplit,
                        hasStemEdits: extractedParagraph.wasInlineSplit
                    )
                    pendingMedia.removeAll()
                } else if extractedParagraph.wasInlineSplit {
                    currentDraft?.hasContentEdits = true
                    currentDraft?.hasStemEdits = true
                }
                currentDraft?.type = .multipleChoice
                for opt in mcOptions {
                    currentDraft?.options.append(opt.fullOption)
                    if opt.isMarked {
                        currentDraft?.answerText = opt.label
                    }
                }
                if mcOptions.count == 1 && extractedParagraph.hasAnswerMark && currentDraft?.answerText.isEmpty == true {
                    let contentLen = mcOptions[0].fullOption.count
                    let markedLen = extractedParagraph.markedTexts.joined().trimmingCharacters(in: .whitespacesAndNewlines).count
                    let labelUpper = mcOptions[0].label.uppercased()
                    let labelIsMarked = extractedParagraph.markedTexts.contains {
                        let t = $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        return t == labelUpper || t.hasPrefix("\(labelUpper).") || t.hasPrefix("\(labelUpper):")
                    }
                    let strongCoversChoice = extractedParagraph.hasStrongAnswerMark && (labelIsMarked || markedLen * 2 >= contentLen)
                    if strongCoversChoice || markedLen * 3 >= contentLen * 2 {
                        currentDraft?.answerText = mcOptions[0].label
                    }
                }
                continue
            }

            // 4. True/false assertions (single or inline a) ... b) ...)
            let allowDotAssertion = currentPart == "Phần II" || currentDraft?.type == .trueFalse
            let tfAssertions = extractTrueFalseAssertions(from: text, markedTexts: extractedParagraph.markedTexts, allowDot: allowDotAssertion)
            if !tfAssertions.isEmpty {
                if currentDraft == nil {
                    let nextNumber = partQuestionCounts[currentPart, default: 0] + 1
                    let orderInPart = sourcePartCounts[currentPart, default: 0]
                    currentDraft = ImportedQuestionDraft(
                        number: nextNumber,
                        part: currentPart,
                        type: .trueFalse,
                        stem: "",
                        options: [],
                        assertions: [],
                        answerText: "",
                        mediaFileNames: pendingMedia + paragraphMedia,
                        sourcePart: currentPart,
                        sourceOrderInPart: orderInPart,
                        hasContentEdits: extractedParagraph.wasInlineSplit,
                        hasStemEdits: extractedParagraph.wasInlineSplit
                    )
                    pendingMedia.removeAll()
                } else if extractedParagraph.wasInlineSplit {
                    currentDraft?.hasContentEdits = true
                    currentDraft?.hasStemEdits = true
                }
                currentDraft?.type = .trueFalse
                for ass in tfAssertions {
                    currentDraft?.assertions.append(ass.fullAssertion)
                    if ass.isMarked {
                        let existing = currentDraft?.answerText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        let existingSet = Set(existing.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
                        if !existingSet.contains(ass.label) {
                            currentDraft?.answerText = existing.isEmpty ? ass.label : existing + ", " + ass.label
                        }
                    }
                }
                continue
            }

            if currentDraft?.type == .shortAnswer, let match = capture(regex: shortAnswerUpperPrefixRegex, in: text) {
                currentDraft?.answerText = match[1].trimmingCharacters(in: .whitespacesAndNewlines)
                continue
            }
            if lowercased.hasPrefix("dap an:") || lowercased.hasPrefix("da:") || lowercased.hasPrefix("dap an la:") || lowercased.hasPrefix("dap an dung:") || lowercased.hasPrefix("dap an dung la:") || lowercased.hasPrefix("huong dan:") || lowercased.hasPrefix("chon ") {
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
                !currentDraft!.assertions.isEmpty
            )

            if currentIsComplete || (extractedParagraph.hasNumPr && currentDraft != nil) {
                if let draftToSave = currentDraft {
                    appendDraft(draftToSave)
                }
                let nextNumber = partQuestionCounts[currentPart, default: 0] + 1
                let orderInPart = sourcePartCounts[currentPart, default: 0]
                let type: QuestionType = currentPartIsEssay ? .essay : defaultQuestionType(for: currentPart, text: text, isEssay: currentPartIsEssay)
                currentDraft = ImportedQuestionDraft(
                    number: nextNumber,
                    part: currentPart,
                    type: type,
                    stem: text,
                    options: [],
                    assertions: [],
                    answerText: "",
                    mediaFileNames: pendingMedia + paragraphMedia,
                    sourcePart: currentPart,
                    sourceOrderInPart: orderInPart,
                    hasContentEdits: extractedParagraph.wasInlineSplit,
                    hasStemEdits: extractedParagraph.wasInlineSplit
                )
                pendingMedia.removeAll()
                continue
            }

            if currentDraft == nil {
                if !isHeaderParagraph(text, hasNumPr: extractedParagraph.hasNumPr) {
                    let nextNumber = partQuestionCounts[currentPart, default: 0] + 1
                    let orderInPart = sourcePartCounts[currentPart, default: 0]
                    let type: QuestionType = currentPartIsEssay ? .essay : defaultQuestionType(for: currentPart, text: text, isEssay: currentPartIsEssay)
                    currentDraft = ImportedQuestionDraft(
                        number: nextNumber,
                        part: currentPart,
                        type: type,
                        stem: text,
                        options: [],
                        assertions: [],
                        answerText: "",
                        mediaFileNames: pendingMedia + paragraphMedia,
                        sourcePart: currentPart,
                        sourceOrderInPart: orderInPart,
                        hasContentEdits: extractedParagraph.wasInlineSplit,
                        hasStemEdits: extractedParagraph.wasInlineSplit
                    )
                    pendingMedia.removeAll()
                }
                continue
            }

            currentDraft?.mediaFileNames.append(contentsOf: paragraphMedia)
            if extractedParagraph.wasInlineSplit {
                currentDraft?.hasContentEdits = true
                currentDraft?.hasStemEdits = true
            }
            if currentDraft?.stem.isEmpty == true {
                currentDraft?.stem = text
            } else {
                currentDraft?.stem += "\n" + text
            }
        }

        if let currentDraft {
            appendDraft(currentDraft)
        }
        guard !paragraphs.isEmpty else { throw WordImportError.missingDocumentXML }
        var info = extractExamInfo(from: paragraphs)
        if info.grade.isEmpty,
           let match = capture(regex: filenameGradeRegex, in: url.deletingPathExtension().lastPathComponent) {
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
        process.standardError = FileHandle.nullDevice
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
        let uniqueEntries = Array(Set(entries))
        guard !uniqueEntries.isEmpty else { return [] }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-j", "-o", "-q", url.path] + uniqueEntries + ["-d", directory.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        var savedPaths: [String] = []
        if process.terminationStatus == 0 {
            for entry in uniqueEntries {
                let fileName = URL(fileURLWithPath: entry).lastPathComponent
                let destination = directory.appendingPathComponent(fileName)
                if FileManager.default.fileExists(atPath: destination.path) {
                    savedPaths.append(destination.path)
                }
            }
            return savedPaths
        }

        for entry in uniqueEntries {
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

    private static func capture(regex: NSRegularExpression?, in text: String) -> [String]? {
        guard let regex else { return nil }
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
        if let match = capture(regex: academicYearRegex, in: header) { info.academicYear = match[0] }
        if let match = capture(regex: durationRegex, in: header) { info.durationMinutes = match[0] }
        if let match = capture(regex: subjectRegex, in: header) {
            info.subject = match[0].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if info.subject.isEmpty, let line = headerLines.first(where: { $0.uppercased().contains("MÔN") }) {
            info.subject = line.replacingOccurrences(of: "(?i)^MÔN(?: HỌC)?\\s*[:：]?\\s*", with: "", options: .regularExpression)
        }
        if let match = capture(regex: gradeRegex, in: info.subject) { info.grade = match[0] }
        if info.grade.isEmpty, let match = capture(regex: gradeRegex, in: upper) { info.grade = match[0] }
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
        guard let regex = questionSplitRegex else {
            return extracted
        }

        func filteredMarks(for chunk: String, from p: DocumentXMLTextExtractor.ExtractedParagraph) -> (marked: [String], hasMark: Bool, hasStrong: Bool) {
            let chunkLower = chunk.lowercased()
            let matchingMarks = p.markedTexts.filter { mark in
                let trimmed = mark.trimmingCharacters(in: .whitespacesAndNewlines)
                return !trimmed.isEmpty && chunkLower.contains(trimmed.lowercased())
            }
            let hasMark = !matchingMarks.isEmpty
            return (matchingMarks, hasMark, hasMark && p.hasStrongAnswerMark)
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
                var chunks: [String] = []
                var prevIndex = text.startIndex
                for nextIdx in splitPoints {
                    let chunk = String(text[prevIndex..<nextIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !chunk.isEmpty { chunks.append(chunk) }
                    prevIndex = nextIdx
                }
                let lastChunk = String(text[prevIndex..<text.endIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !lastChunk.isEmpty { chunks.append(lastChunk) }

                for (idx, chunk) in chunks.enumerated() {
                    let marks = filteredMarks(for: chunk, from: p)
                    result.append(DocumentXMLTextExtractor.ExtractedParagraph(
                        text: chunk,
                        relationshipIDs: idx == 0 ? p.relationshipIDs : [],
                        underlinedTexts: marks.marked,
                        hasAnswerMark: marks.hasMark,
                        hasStrongAnswerMark: marks.hasStrong,
                        markedTexts: marks.marked,
                        hasNumPr: idx == 0 ? p.hasNumPr : false,
                        wasInlineSplit: true
                    ))
                }
            } else if text.contains("\n") {
                let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                if lines.count > 1 {
                    for (idx, line) in lines.enumerated() {
                        let marks = filteredMarks(for: line, from: p)
                        result.append(DocumentXMLTextExtractor.ExtractedParagraph(
                            text: line,
                            relationshipIDs: idx == 0 ? p.relationshipIDs : [],
                            underlinedTexts: marks.marked,
                            hasAnswerMark: marks.hasMark,
                            hasStrongAnswerMark: marks.hasStrong,
                            markedTexts: marks.marked,
                            hasNumPr: idx == 0 ? p.hasNumPr : false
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
            .replacingOccurrences(of: "đ", with: "d")
        return folded.contains("tu luan") || folded.contains("trinh bay loi giai")
    }

    static func detectPart(in text: String) -> (name: String, isEssay: Bool)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: #"^(?:Câu|Question|Bài)\s*\d+\s*[:：.]"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return nil
        }
        let folded = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "đ", with: "d")
        guard folded.count <= 140 else { return nil }
        let isEssay = folded.contains("tu luan") || folded.contains("trinh bay loi giai")
        if let regex = partDetectRegex,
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
        if folded.count <= 80,
           folded.range(of: #"^(?:[ivx0-9a-d]+\s*[.)]\s*)?(?:phan\s+)?(?:tu\s+luan|bai\s+tap\s+tu\s+luan)\b"#, options: .regularExpression) != nil {
            return ("Phần IV", true)
        }
        return nil
    }

    static func isPartInstruction(_ text: String, hasActiveQuestion: Bool = false) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.range(of: #"^(?:Câu|Question|Bài)\s*\d+\s*[:：.]"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return false
        }
        if trimmed.range(of: #"^[A-Da-d]\s*[\):.]"#, options: .regularExpression) != nil {
            return false
        }
        let folded = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "đ", with: "d")
        let strongPatterns = [
            "thi sinh tra loi",
            "hoc sinh tra loi",
            "tra loi tu cau",
            "tu cau 1 den",
            "tu cau 1 den cau",
            "thi sinh trinh bay",
            "hoc sinh trinh bay",
            "trinh bay chi tiet loi giai",
            "trong moi y a), b)",
            "trong moi y a, b",
            "chon dung hoac sai",
            "chon dung/sai",
            "moi cau hoi thi sinh chi chon",
            "thi sinh chi chon mot phuong an",
            "chi chon mot phuong an",
            "thi sinh dien dap an",
            "thi sinh ghi dap an",
            "huong dan lam bai",
            "huong dan thi sinh",
            "phieu tra loi trac nghiem",
            "loi giai cac cau hoi"
        ]
        if strongPatterns.contains(where: { folded.contains($0) }) {
            return true
        }
        guard !hasActiveQuestion else { return false }
        let headerOnlyPatterns = [
            "trinh bay loi giai",
            "trinh bay chi tiet",
            "ghi cong thuc va don vi",
            "dung hoac sai",
            "chon mot phuong an",
            "dien dap an",
            "ghi dap an",
            "dien ket qua",
            "ghi ket qua",
            "phieu tra loi",
            "cac cau hoi sau",
            "cac cau hoi sau day",
            "luu y",
            "chu y"
        ]
        return headerOnlyPatterns.contains { folded.contains($0) }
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
        let strippedDecor = text.trimmingCharacters(in: CharacterSet(charactersIn: "-–—_.*• \t\n\r"))
        if strippedDecor.isEmpty { return true }
        let upper = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .uppercased()
            .replacingOccurrences(of: "Đ", with: "D")
        let prefixes = [
            "TRUONG ", "TO ", "SO GD", "PHONG GD", "DE THI", "DE KIEM TRA", "(DE THI CO",
            "NAM HOC", "MON HOC", "MON:", "THOI GIAN", "HO VA TEN", "SO BAO DANH",
            "SBD:", "SBD ", "MA DE", "HOC KY", "HK1", "HK2", "BANG DAP AN", "HUONG DAN CHAM"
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

        guard let labelRegex = mcLabelRegex else { return [] }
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

            let isMarked = isMarkedChoice(label: lbl, rawContent: rawContent, fullText: fullOption, markedTexts: markedTexts, trueFalse: false)
            results.append((lbl, fullOption, isMarked))
        }
        return results
    }

    private static func isMarkedChoice(label: String, rawContent: String, fullText: String, markedTexts: [String], trueFalse: Bool) -> Bool {
        func normalizeSpaces(_ s: String) -> String {
            s.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        }
        let normLabel = trueFalse ? label.lowercased() : label.uppercased()
        let normContent = normalizeSpaces(rawContent)
        let normFull = normalizeSpaces(fullText)
        let expectedPunct = trueFalse ? ["\(normLabel))", "\(normLabel).", "\(normLabel):"] : ["\(normLabel).", "\(normLabel):"]

        func matchesCandidate(_ candidate: String) -> Bool {
            let normM = normalizeSpaces(candidate)
            guard !normM.isEmpty else { return false }
            let casedM = trueFalse ? normM.lowercased() : normM.uppercased()
            if casedM == normLabel || expectedPunct.contains(casedM) {
                return true
            }
            if !normContent.isEmpty && normM.caseInsensitiveCompare(normContent) == .orderedSame {
                return true
            }
            if normM.caseInsensitiveCompare(normFull) == .orderedSame {
                return true
            }
            if expectedPunct.contains(where: { casedM.hasPrefix($0) }) {
                let tail = normalizeSpaces(normM.replacingOccurrences(of: #"^[A-Za-z]\s*[:\)\.]\s*"#, with: "", options: .regularExpression))
                if !normContent.isEmpty && tail.caseInsensitiveCompare(normContent) == .orderedSame {
                    return true
                }
            }
            return false
        }

        if markedTexts.contains(where: matchesCandidate) {
            return true
        }
        if markedTexts.count >= 2 {
            let joined = markedTexts.joined()
            if matchesCandidate(joined) {
                return true
            }
        }
        return false
    }

    static func extractTrueFalseAssertions(from text: String, markedTexts: [String], allowDot: Bool = true) -> [(label: String, fullAssertion: String, isMarked: Bool)] {
        let textStripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let startPattern = allowDot ? #"^[a-d]\s*[\):.]"# : #"^[a-d]\s*[\):]"#
        guard textStripped.range(of: startPattern, options: .regularExpression) != nil else {
            return []
        }

        guard let labelRegex = allowDot ? tfLabelAllowDotRegex : tfLabelNoDotRegex else { return [] }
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

            let isMarked = isMarkedChoice(label: lbl, rawContent: rawContent, fullText: fullAssertion, markedTexts: markedTexts, trueFalse: true)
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
        var hasStrongAnswerMark: Bool = false
        var markedTexts: [String]
        var hasNumPr: Bool = false
        var wasInlineSplit: Bool = false
    }

    private struct LineState {
        var text = ""
        var relationshipIDs: [String] = []
        var underlinedTexts: [String] = []
        var markedTexts: [String] = []
        var hasAnswerMark = false
        var hasStrongAnswerMark = false
    }

    private struct ParagraphState {
        var lines: [LineState] = [LineState()]
        var hasNumPr = false
    }

    private struct RunMarkState {
        var isUnderlined = false
        var isRed = false
        var isHighlighted = false
    }

    var paragraphs: [ExtractedParagraph] = []
    private var paragraphStack: [ParagraphState] = []
    private var runStack: [RunMarkState] = []
    private var textBuffer = ""
    private var fallbackDepth = 0

    private func appendText(_ str: String) {
        guard !paragraphStack.isEmpty else { return }
        let pIdx = paragraphStack.count - 1
        let lIdx = paragraphStack[pIdx].lines.count - 1
        paragraphStack[pIdx].lines[lIdx].text += str
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "mc:Fallback" {
            fallbackDepth += 1
            return
        }
        guard fallbackDepth == 0 else { return }
        if elementName == "w:p" {
            paragraphStack.append(ParagraphState())
        }
        if elementName == "w:numPr", !paragraphStack.isEmpty {
            paragraphStack[paragraphStack.count - 1].hasNumPr = true
        }
        if elementName == "w:r" {
            runStack.append(RunMarkState())
        }
        if elementName == "m:num" { appendText("(") }
        if elementName == "m:den" { appendText(")/(") }
        if elementName == "m:sub" { appendText("_{") }
        if elementName == "m:sup" { appendText("^{") }
        if elementName == "w:object" || elementName == "w:drawing" { appendText(" [Công thức] ") }
        if elementName == "m:oMath" { appendText(" ") }
        if elementName == "w:u", !runStack.isEmpty, !paragraphStack.isEmpty {
            let val = attributeDict["w:val"]?.lowercased() ?? "single"
            if val != "none" {
                runStack[runStack.count - 1].isUnderlined = true
                let pIdx = paragraphStack.count - 1
                let lIdx = paragraphStack[pIdx].lines.count - 1
                paragraphStack[pIdx].lines[lIdx].hasAnswerMark = true
            }
        }
        if elementName == "w:color", let value = attributeDict["w:val"], !runStack.isEmpty, !paragraphStack.isEmpty {
            let lower = value.lowercased()
            if WordImportService.isReddishColor(lower) {
                runStack[runStack.count - 1].isRed = true
                let pIdx = paragraphStack.count - 1
                let lIdx = paragraphStack[pIdx].lines.count - 1
                paragraphStack[pIdx].lines[lIdx].hasAnswerMark = true
                paragraphStack[pIdx].lines[lIdx].hasStrongAnswerMark = true
            }
        }
        if elementName == "w:highlight", let val = attributeDict["w:val"]?.lowercased(), val != "none", !runStack.isEmpty, !paragraphStack.isEmpty {
            runStack[runStack.count - 1].isHighlighted = true
            let pIdx = paragraphStack.count - 1
            let lIdx = paragraphStack[pIdx].lines.count - 1
            paragraphStack[pIdx].lines[lIdx].hasAnswerMark = true
            paragraphStack[pIdx].lines[lIdx].hasStrongAnswerMark = true
        }
        if elementName == "w:t" || elementName == "m:t" { textBuffer = "" }
        if elementName == "a:blip", let relationshipID = attributeDict["r:embed"], !paragraphStack.isEmpty {
            let pIdx = paragraphStack.count - 1
            let lIdx = paragraphStack[pIdx].lines.count - 1
            paragraphStack[pIdx].lines[lIdx].relationshipIDs.append(relationshipID)
        }
        if elementName == "v:imagedata", let relationshipID = attributeDict["r:id"], !paragraphStack.isEmpty {
            let pIdx = paragraphStack.count - 1
            let lIdx = paragraphStack[pIdx].lines.count - 1
            paragraphStack[pIdx].lines[lIdx].relationshipIDs.append(relationshipID)
        }
        if elementName == "w:br", !paragraphStack.isEmpty {
            let brType = attributeDict["w:type"]?.lowercased()
            if brType != "page" && brType != "column" {
                paragraphStack[paragraphStack.count - 1].lines.append(LineState())
            }
        }
        if elementName == "w:cr", !paragraphStack.isEmpty {
            paragraphStack[paragraphStack.count - 1].lines.append(LineState())
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard fallbackDepth == 0 else { return }
        textBuffer += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "mc:Fallback" {
            if fallbackDepth > 0 { fallbackDepth -= 1 }
            return
        }
        guard fallbackDepth == 0 else { return }
        if (elementName == "w:t" || elementName == "m:t"), !paragraphStack.isEmpty {
            let runText = textBuffer
            appendText(runText)
            let pIdx = paragraphStack.count - 1
            let lIdx = paragraphStack[pIdx].lines.count - 1
            let run = runStack.last
            if !runText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if run?.isUnderlined == true {
                    paragraphStack[pIdx].lines[lIdx].underlinedTexts.append(runText)
                }
                if run?.isUnderlined == true || run?.isRed == true || run?.isHighlighted == true {
                    paragraphStack[pIdx].lines[lIdx].markedTexts.append(runText)
                }
            }
        }
        if elementName == "w:r" {
            _ = runStack.popLast()
        }
        if elementName == "m:den" { appendText(")") }
        if elementName == "m:sub" || elementName == "m:sup" { appendText("}") }
        if elementName == "w:p", let finished = paragraphStack.popLast() {
            if !paragraphStack.isEmpty {
                // Nested <w:p> inside a textbox/shape: fold into outer paragraph's current line without clobbering it
                let pIdx = paragraphStack.count - 1
                let lIdx = paragraphStack[pIdx].lines.count - 1
                let nestedText = finished.lines.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
                if !nestedText.isEmpty {
                    let existing = paragraphStack[pIdx].lines[lIdx].text
                    paragraphStack[pIdx].lines[lIdx].text = existing.isEmpty ? nestedText : existing + " " + nestedText
                }
                for line in finished.lines {
                    paragraphStack[pIdx].lines[lIdx].relationshipIDs.append(contentsOf: line.relationshipIDs)
                }
            } else {
                var numPrAssigned = false
                for line in finished.lines {
                    let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty || !line.relationshipIDs.isEmpty {
                        let applyNumPr = finished.hasNumPr && !numPrAssigned
                        numPrAssigned = true
                        paragraphs.append(ExtractedParagraph(
                            text: text,
                            relationshipIDs: line.relationshipIDs,
                            underlinedTexts: line.underlinedTexts,
                            hasAnswerMark: line.hasAnswerMark,
                            hasStrongAnswerMark: line.hasStrongAnswerMark,
                            markedTexts: line.markedTexts,
                            hasNumPr: applyNumPr
                        ))
                    }
                }
            }
        }
        if elementName == "w:tab" { appendText("\t") }
    }
}

extension ImportedQuestionDraft {
    private static let embeddedSameLineRegex = try? NSRegularExpression(pattern: #"(?:^|[\n\r]|(?<=[.?!])\s+)(?:Câu|Question|Bài)\s+(\d+)\s*[:：.]"#)
    private static let embeddedSplitRegex = try? NSRegularExpression(pattern: #"(?:^|[\n\r]|(?<=[.?!])\s+)(?:Câu|Question|Bài)\s+(\d+)\s*[:：.]\s*(.*)$"#, options: [.dotMatchesLineSeparators])

    var hasMultipleQuestions: Bool {
        guard let regex = Self.embeddedSameLineRegex else { return false }
        let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
        return regex.matches(in: stem, range: range).contains { match in
            guard let numRange = Range(match.range(at: 1), in: stem),
                  let foundNumber = Int(stem[numRange]) else { return false }
            return foundNumber != self.number
        }
    }

    func splitIfMultiple() -> (ImportedQuestionDraft, ImportedQuestionDraft)? {
        guard let regex = Self.embeddedSplitRegex else { return nil }
        let nsRange = NSRange(stem.startIndex..<stem.endIndex, in: stem)
        guard let match = regex.matches(in: stem, range: nsRange).first(where: { m in
                  guard let numRange = Range(m.range(at: 1), in: stem),
                        let foundNumber = Int(stem[numRange]) else { return false }
                  return foundNumber != self.number
              }),
              let fullRange = Range(match.range, in: stem),
              let numRange = Range(match.range(at: 1), in: stem),
              let remainingRange = Range(match.range(at: 2), in: stem) else { return nil }
        let secondNum = Int(stem[numRange]) ?? (self.number + 1)
        let firstStem = String(stem[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let secondStem = String(stem[remainingRange]).trimmingCharacters(in: .whitespacesAndNewlines)

        var q1 = self
        q1.stem = firstStem
        q1.options = []
        q1.assertions = []
        q1.answerText = ""
        if q1.type == .multipleChoice,
           let optRange = firstStem.range(of: #"(?:^|\n|\s{2,})A\s*[:.]"#, options: .regularExpression) {
            let optTail = String(firstStem[optRange.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let extracted = WordImportService.extractMultipleChoiceOptions(from: optTail, markedTexts: [])
            if extracted.count >= 2 {
                q1.options = extracted.map(\.fullOption)
                q1.stem = String(firstStem[..<optRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        q1.sourceOrderInPart = -1
        q1.hasContentEdits = true
        q1.hasStemEdits = true

        let q2 = ImportedQuestionDraft(
            number: secondNum,
            part: self.part,
            type: self.type,
            stem: secondStem,
            options: self.options,
            assertions: self.assertions,
            answerText: self.answerText,
            mediaFileNames: [],
            sourcePart: self.sourcePart,
            sourceOrderInPart: -1,
            hasContentEdits: true,
            hasStemEdits: true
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
