import SwiftUI
import SwiftData

struct QuestionEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    private let question: Question?
    @State private var code: String
    @State private var grade: Int
    @State private var topic: String
    @State private var difficulty: QuestionDifficulty
    @State private var stem: String
    @State private var options: [String]
    @State private var correctOption: Int
    @State private var explanation: String
    @State private var validationMessage: String?

    init(question: Question?) {
        self.question = question
        let defaultCode = "MMX-12-" + String(UUID().uuidString.prefix(6)).uppercased()
        _code = State(initialValue: question?.code ?? defaultCode)
        _grade = State(initialValue: question?.grade ?? 12)
        _topic = State(initialValue: question?.curriculum?.title ?? "")
        _difficulty = State(initialValue: question?.difficulty ?? .nhậnBiết)
        _stem = State(initialValue: question?.stem ?? "")
        _options = State(initialValue: question.map { existing in
            let ordered = existing.options.sorted { $0.orderIndex < $1.orderIndex }
            return (0..<4).map { index in ordered.indices.contains(index) ? ordered[index].content : "" }
        } ?? ["", "", "", ""])
        _correctOption = State(initialValue: question.map { existing in
            let ordered = existing.options.sorted { $0.orderIndex < $1.orderIndex }
            return ordered.firstIndex(where: { $0.isCorrect }) ?? 0
        } ?? 0)
        _explanation = State(initialValue: question?.explanation ?? "")
    }

    private var canSave: Bool {
        !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        options.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(question == nil ? "Thêm câu hỏi" : "Sửa câu hỏi")
                        .font(.title2.weight(.semibold))
                    Text("Trắc nghiệm một đáp án")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                }
                Spacer()
                Button("Hủy") { dismiss() }
                Button("Lưu") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
            }
            .padding(22)
            Divider()

            Form {
                Section("Phân loại") {
                    TextField("Mã câu", text: $code)
                    Picker("Khối", selection: $grade) {
                        ForEach(9...12, id: \.self) { Text("Lớp \($0)").tag($0) }
                    }
                    CurriculumPicker(grade: $grade, topic: $topic)
                    Picker("Mức độ", selection: $difficulty) {
                        ForEach(QuestionDifficulty.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                }

                Section("Nội dung câu hỏi") {
                    TextEditor(text: $stem)
                        .frame(minHeight: 110)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                }

                Section("Phương án trả lời") {
                    ForEach(options.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: correctOption == index ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(correctOption == index ? .green : .secondary)
                                .onTapGesture { correctOption = index }
                            Text(["A", "B", "C", "D"][index] + ".")
                                .fontWeight(.medium)
                                .frame(width: 24, alignment: .leading)
                            TextField("Nội dung phương án", text: $options[index], axis: .vertical)
                        }
                    }
                    Text("Bấm vào vòng tròn để chọn đáp án đúng.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Lời giải") {
                    TextEditor(text: $explanation)
                        .frame(minHeight: 80)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                }

                if let validationMessage {
                    Section {
                        Label(validationMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 680, minHeight: 650)
    }

    private func save() {
        guard canSave else {
            validationMessage = "Hãy nhập nội dung câu hỏi và đủ bốn phương án."
            return
        }

        let target: Question
        if let question {
            target = question
            target.code = code.trimmingCharacters(in: .whitespacesAndNewlines)
            target.grade = grade
            target.stem = stem
            target.difficulty = difficulty
            target.explanation = explanation
            target.updatedAt = .now
            target.answerStatus = .complete
            target.status = .draft
            target.options.forEach { modelContext.delete($0) }
            target.options = []
        } else {
            target = Question(code: code.trimmingCharacters(in: .whitespacesAndNewlines), grade: grade, type: .multipleChoice, stem: stem)
            target.difficulty = difficulty
            target.explanation = explanation
            target.answerStatus = .complete
            modelContext.insert(target)
        }

        for (index, content) in options.enumerated() {
            let option = QuestionOption(label: String("ABCD".map(String.init)[index]), content: content, orderIndex: index, isCorrect: index == correctOption)
            option.question = target
            target.options.append(option)
        }

        let normalizedTopic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedTopic.isEmpty {
            target.curriculum = nil
        } else {
            let existingNodes = (try? modelContext.fetch(FetchDescriptor<CurriculumNode>())) ?? []
            if let existing = existingNodes.first(where: { $0.grade == grade && $0.title == normalizedTopic }) {
                target.curriculum = existing
            } else {
                let newNode = CurriculumNode(grade: grade, title: normalizedTopic)
                modelContext.insert(newNode)
                target.curriculum = newNode
            }
        }

        try? modelContext.save()
        dismiss()
    }
}
