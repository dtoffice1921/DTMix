import SwiftUI
import SwiftData

struct ShortAnswerEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    private let question: Question?
    @State private var code: String
    @State private var grade: Int
    @State private var topic: String
    @State private var difficulty: QuestionDifficulty
    @State private var stem: String
    @State private var answerText: String
    @State private var explanation: String

    init(question: Question?) {
        self.question = question
        let defaultCode = "MMX-12-" + String(UUID().uuidString.prefix(6)).uppercased()
        _code = State(initialValue: question?.code ?? defaultCode)
        _grade = State(initialValue: question?.grade ?? 12)
        _topic = State(initialValue: question?.curriculum?.title ?? "")
        _difficulty = State(initialValue: question?.difficulty ?? .vậnDụng)
        _stem = State(initialValue: question?.stem ?? "")
        _answerText = State(initialValue: question?.shortAnswer?.answerText ?? "")
        _explanation = State(initialValue: question?.explanation ?? "")
    }

    private var isEssay: Bool {
        question?.type == .essay
    }

    private var canSave: Bool {
        !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (isEssay || !answerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(question == nil ? "Thêm câu hỏi" : "Sửa câu hỏi")
                        .font(.title2.weight(.semibold))
                    Text(isEssay ? "Câu hỏi tự luận" : "Trắc nghiệm trả lời ngắn")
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
                        .frame(minHeight: 120)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                }

                Section("Đáp án") {
                    TextEditor(text: $answerText)
                        .frame(minHeight: 60)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                    Text("MMix giữ nguyên đáp án thầy nhập, ví dụ: A. 12,5. Không tự thêm đơn vị hoặc sai số.")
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
        .frame(minWidth: 680, minHeight: 650)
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
            if let oldAnswer = target.shortAnswer {
                modelContext.delete(oldAnswer)
            }
            target.shortAnswer = nil
        } else {
            target = Question(code: code.trimmingCharacters(in: .whitespacesAndNewlines), grade: grade, type: .shortAnswer, stem: stem)
            target.difficulty = difficulty
            target.explanation = explanation
            target.answerStatus = .complete
            modelContext.insert(target)
        }

        let trimmedAnswer = answerText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAnswer.isEmpty {
            let answer = ShortAnswer(answerText: answerText)
            answer.question = target
            target.shortAnswer = answer
        }
        if isEssay {
            target.answerStatus = .complete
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
