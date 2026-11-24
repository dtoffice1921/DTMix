import SwiftUI
import SwiftData

struct TrueFalseEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    private let question: Question?
    @State private var code: String
    @State private var grade: Int
    @State private var topic: String
    @State private var difficulty: QuestionDifficulty
    @State private var stem: String
    @State private var assertions: [String]
    @State private var correctAnswers: [Bool]
    @State private var explanation: String

    init(question: Question?) {
        self.question = question
        let defaultCode = "MMX-12-" + String(UUID().uuidString.prefix(6)).uppercased()
        _code = State(initialValue: question?.code ?? defaultCode)
        _grade = State(initialValue: question?.grade ?? 12)
        _topic = State(initialValue: question?.curriculum?.title ?? "")
        _difficulty = State(initialValue: question?.difficulty ?? .nhậnBiết)
        _stem = State(initialValue: question?.stem ?? "")
        _assertions = State(initialValue: question.map { existing in
            let ordered = existing.assertions.sorted { $0.orderIndex < $1.orderIndex }
            return (0..<4).map { index in ordered.indices.contains(index) ? ordered[index].content : "" }
        } ?? ["", "", "", ""])
        _correctAnswers = State(initialValue: question.map { existing in
            let ordered = existing.assertions.sorted { $0.orderIndex < $1.orderIndex }
            return (0..<4).map { index in ordered.indices.contains(index) && ordered[index].isCorrect }
        } ?? [false, false, false, false])
        _explanation = State(initialValue: question?.explanation ?? "")
    }

    private var canSave: Bool {
        !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        assertions.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(question == nil ? "Thêm câu hỏi" : "Sửa câu hỏi")
                        .font(.title2.weight(.semibold))
                    Text("Trắc nghiệm Đúng / Sai")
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
                        .frame(minHeight: 100)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                }

                Section("Các mệnh đề") {
                    ForEach(assertions.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text(["a", "b", "c", "d"][index] + ")")
                                    .fontWeight(.medium)
                                    .frame(width: 24, alignment: .leading)
                                Spacer()
                                Toggle("Mệnh đề đúng", isOn: $correctAnswers[index])
                                    .toggleStyle(.checkbox)
                            }
                            TextEditor(text: $assertions[index])
                                .frame(minHeight: 55)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                        }
                    }
                    Text("Khi xuất đáp án, các mệnh đề được chọn sẽ được gạch dưới; nội dung không thêm chữ Đúng hoặc Sai.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Lời giải") {
                    TextEditor(text: $explanation)
                        .frame(minHeight: 80)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                }
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 700, minHeight: 700)
    }

    private func save() {
        guard canSave else { return }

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
            target.assertions.forEach { modelContext.delete($0) }
            target.assertions = []
        } else {
            target = Question(code: code.trimmingCharacters(in: .whitespacesAndNewlines), grade: grade, type: .trueFalse, stem: stem)
            target.difficulty = difficulty
            target.explanation = explanation
            target.answerStatus = .complete
            modelContext.insert(target)
        }

        for (index, content) in assertions.enumerated() {
            let assertion = QuestionAssertion(label: ["a", "b", "c", "d"][index], content: content, orderIndex: index, isCorrect: correctAnswers[index])
            assertion.question = target
            target.assertions.append(assertion)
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
