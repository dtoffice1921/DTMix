import Foundation

struct MixedQuestion: Identifiable {
    let id = UUID()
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
}

struct MixedVariant: Identifiable {
    let id = UUID()
    var code: Int
    var questions: [MixedQuestion]
}

enum MixingEngine {
    private static let optionLabels = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L"]
    private static let assertionLabels = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l"]

    static func partRank(_ part: String) -> Int {
        let lower = part.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        if lower.contains("iv") || lower.contains("4") { return 4 }
        if lower.contains("iii") || lower.contains("3") { return 3 }
        if lower.contains("ii") || lower.contains("2") { return 2 }
        if lower.contains("i") || lower.contains("1") { return 1 }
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
            MixedQuestion(sourceNumber: draft.number, number: draft.number, part: draft.part, type: draft.type, stem: draft.stem, options: draft.options, assertions: draft.assertions, answerText: draft.answerText, sourceOptionIndices: Array(draft.options.indices), sourceAssertionIndices: Array(draft.assertions.indices))
        }
        let shuffleQuestions = rule == 1 || rule == 3
        let shuffleAnswers = rule == 2 || rule == 3
        if shuffleQuestions { working.shuffle() }
        for index in working.indices {
            guard shuffleAnswers else { continue }
            if working[index].type == .multipleChoice {
                let originalAnswer = working[index].answerText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let correctContent = working[index].options.first(where: { option in
                    option.prefix(1).uppercased() == originalAnswer
                }).map(contentOnly)
                let shuffledIndices = working[index].sourceOptionIndices.shuffled()
                let shuffled = shuffledIndices.compactMap { working[index].options.indices.contains($0) ? working[index].options[$0] : nil }
                working[index].sourceOptionIndices = shuffledIndices
                working[index].options = relabel(shuffled, labels: optionLabels, separator: ". ")
                if let correctContent, let newIndex = working[index].options.firstIndex(where: { contentOnly($0) == correctContent }) {
                    if optionLabels.indices.contains(newIndex) {
                        working[index].answerText = optionLabels[newIndex]
                    }
                }
            } else if working[index].type == .trueFalse {
                let originalAnswers = Set(working[index].answerText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
                let correctContents = Set(working[index].assertions.compactMap { assertion -> String? in
                    let label = assertion.first.map(String.init)?.lowercased() ?? ""
                    return originalAnswers.contains(label) ? contentOnly(assertion) : nil
                })
                let shuffledIndices = working[index].sourceAssertionIndices.shuffled()
                let shuffled = shuffledIndices.compactMap { working[index].assertions.indices.contains($0) ? working[index].assertions[$0] : nil }
                working[index].sourceAssertionIndices = shuffledIndices
                working[index].assertions = relabel(shuffled, labels: assertionLabels, separator: ") ")
                working[index].answerText = working[index].assertions.enumerated().compactMap { i, assertion in
                    guard correctContents.contains(contentOnly(assertion)), assertionLabels.indices.contains(i) else { return nil }
                    return assertionLabels[i]
                }.joined(separator: ", ")
            }
        }
        return working.enumerated().map { index, question in
            var result = question
            result.number = index + 1
            return result
        }
    }

    private static func relabel(_ values: [String], labels: [String], separator: String) -> [String] {
        values.enumerated().map { index, value in
            let content = value.replacingOccurrences(of: "^[A-Za-z][.)]\\s*", with: "", options: .regularExpression)
            let label = labels.indices.contains(index) ? labels[index] : "\(index + 1)"
            return "\(label)\(separator)\(content)"
        }
    }

    private static func contentOnly(_ value: String) -> String {
        value.replacingOccurrences(of: "^[A-Za-z][.)]\\s*", with: "", options: .regularExpression)
    }
}
