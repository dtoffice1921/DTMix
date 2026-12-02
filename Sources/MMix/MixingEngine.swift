import Foundation

struct MixedQuestion: Identifiable, Sendable {
    let id = UUID()
    var sourceDraftID: UUID? = nil
    var sourceNumber: Int
    var number: Int
    var part: String
    var type: QuestionType
    var stem: String
    var options: [String]
    var assertions: [String]
    var answerText: String
    var sourceOptionIndices: [Int] = []
    var sourceAssertionIndices: [Int] = []
    var sourcePart: String = ""
    var sourceOrderInPart: Int = -1
    var hasContentEdits: Bool = false
    var hasStemEdits: Bool = false
}

struct MixedVariant: Identifiable, Sendable {
    let id = UUID()
    var code: Int
    var questions: [MixedQuestion]
}

enum MixingEngine {
    private static let optionLabels = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L"]
    private static let assertionLabels = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l"]

    static func partRank(_ part: String) -> Int {
        if let detected = WordImportService.detectPart(in: part)?.name {
            switch detected {
            case "Phần I": return 1
            case "Phần II": return 2
            case "Phần III": return 3
            case "Phần IV": return 4
            default: break
            }
        }
        let lower = part.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        if lower.range(of: #"\b(?:iv|4)\b"#, options: .regularExpression) != nil { return 4 }
        if lower.range(of: #"\b(?:iii|3)\b"#, options: .regularExpression) != nil { return 3 }
        if lower.range(of: #"\b(?:ii|2)\b"#, options: .regularExpression) != nil { return 2 }
        if lower.range(of: #"\b(?:i|1)\b"#, options: .regularExpression) != nil { return 1 }
        return 99
    }

    static func makeVariants(from drafts: [ImportedQuestionDraft], startCode: Int, count: Int, keepPartOrder: Bool, rules: [String: Int]) -> [MixedVariant] {
        guard count > 0 else { return [] }
        return (0..<count).map { offset in
            let grouped = Dictionary(grouping: drafts, by: \.part)
            var parts = grouped.keys.sorted { partRank($0) < partRank($1) }
            if !keepPartOrder { parts.shuffle() }
            let questions = parts.flatMap { part -> [MixedQuestion] in
                let source = grouped[part] ?? []
                let rule = rules[part] ?? 0
                return mixPart(source, rule: rule)
            }
            return MixedVariant(code: startCode + offset, questions: questions)
        }
    }

    private static func mixPart(_ drafts: [ImportedQuestionDraft], rule: Int) -> [MixedQuestion] {
        var working = drafts.map { draft in
            MixedQuestion(
                sourceDraftID: draft.id,
                sourceNumber: draft.number,
                number: draft.number,
                part: draft.part,
                type: draft.type,
                stem: draft.stem,
                options: draft.options,
                assertions: draft.assertions,
                answerText: draft.answerText,
                sourceOptionIndices: Array(draft.options.indices),
                sourceAssertionIndices: Array(draft.assertions.indices),
                sourcePart: draft.sourcePart,
                sourceOrderInPart: draft.sourceOrderInPart,
                hasContentEdits: draft.hasContentEdits,
                hasStemEdits: draft.hasStemEdits
            )
        }
        let shuffleQuestions = rule == 1 || rule == 3
        let shuffleAnswers = rule == 2 || rule == 3
        if shuffleQuestions { working.shuffle() }
        for index in working.indices {
            guard shuffleAnswers else { continue }
            if working[index].type == .multipleChoice {
                let originalAnswer = working[index].answerText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let originalCorrectIndex: Int? = working[index].options.indices.first(where: { optIdx in
                    optionLabel(in: working[index].options[optIdx]) == originalAnswer
                }) ?? optionLabels.firstIndex(of: originalAnswer).flatMap { working[index].options.indices.contains($0) ? $0 : nil }

                let shuffledIndices = working[index].sourceOptionIndices.shuffled()
                let shuffled = shuffledIndices.compactMap { working[index].options.indices.contains($0) ? working[index].options[$0] : nil }
                working[index].sourceOptionIndices = shuffledIndices
                working[index].options = relabel(shuffled, labels: optionLabels, separator: ". ")

                if let origIdx = originalCorrectIndex,
                   let newIndex = shuffledIndices.firstIndex(of: origIdx),
                   optionLabels.indices.contains(newIndex) {
                    working[index].answerText = optionLabels[newIndex]
                }
            } else if working[index].type == .trueFalse {
                let originalAnswers = Set(working[index].answerText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
                var originalCorrectIndices = Set<Int>()
                for (assIdx, assertion) in working[index].assertions.enumerated() {
                    let lbl = assertionLabel(in: assertion) ?? (assertionLabels.indices.contains(assIdx) ? assertionLabels[assIdx] : "")
                    if originalAnswers.contains(lbl) {
                        originalCorrectIndices.insert(assIdx)
                    }
                }

                let shuffledIndices = working[index].sourceAssertionIndices.shuffled()
                let shuffled = shuffledIndices.compactMap { working[index].assertions.indices.contains($0) ? working[index].assertions[$0] : nil }
                working[index].sourceAssertionIndices = shuffledIndices
                working[index].assertions = relabel(shuffled, labels: assertionLabels, separator: ") ")

                working[index].answerText = shuffledIndices.enumerated().compactMap { newIdx, origIdx in
                    guard originalCorrectIndices.contains(origIdx), assertionLabels.indices.contains(newIdx) else { return nil }
                    return assertionLabels[newIdx]
                }.joined(separator: ", ")
            }
        }
        return working.enumerated().map { index, question in
            var result = question
            result.number = index + 1
            return result
        }
    }

    private static let leadingLabelRegex = try? NSRegularExpression(pattern: #"^([A-Za-z])\s*[.):]"#)

    static func optionLabel(in value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = leadingLabelRegex,
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
              let range = Range(match.range(at: 1), in: trimmed) else { return nil }
        return String(trimmed[range]).uppercased()
    }

    static func assertionLabel(in value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = leadingLabelRegex,
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
              let range = Range(match.range(at: 1), in: trimmed) else { return nil }
        return String(trimmed[range]).lowercased()
    }

    static func relabel(_ values: [String], labels: [String], separator: String) -> [String] {
        values.enumerated().map { index, value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let content = trimmed.replacingOccurrences(of: "^[A-Za-z]\\s*[.):]\\s*", with: "", options: .regularExpression)
            let label = labels.indices.contains(index) ? labels[index] : "\(index + 1)"
            return "\(label)\(separator)\(content)"
        }
    }
}
