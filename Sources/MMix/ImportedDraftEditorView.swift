import SwiftUI

struct ImportedDraftEditorView: View {
    @Environment(\.dismiss) private var dismiss
    private let originalDraft: ImportedQuestionDraft
    @State private var draft: ImportedQuestionDraft
    let onSave: (ImportedQuestionDraft) -> Void
    var onSplit: ((ImportedQuestionDraft, ImportedQuestionDraft) -> Void)? = nil

    init(draft: ImportedQuestionDraft, onSave: @escaping (ImportedQuestionDraft) -> Void, onSplit: ((ImportedQuestionDraft, ImportedQuestionDraft) -> Void)? = nil) {
        self.originalDraft = draft
        _draft = State(initialValue: draft)
        self.onSave = onSave
        self.onSplit = onSplit
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin câu hỏi") {
                    HStack {
                        Stepper("Số thứ tự: Câu \(draft.number)", value: $draft.number, in: 1...200)
                        Spacer()
                        Picker("Loại câu hỏi", selection: $draft.type) {
                            Text("Trắc nghiệm (Phần I)").tag(QuestionType.multipleChoice)
                            Text("Đúng / Sai (Phần II)").tag(QuestionType.trueFalse)
                            Text("Trả lời ngắn (Phần III)").tag(QuestionType.shortAnswer)
                            Text("Tự luận (Phần III/IV)").tag(QuestionType.essay)
                        }
                        .pickerStyle(.menu)
                    }
                    if draft.hasMultipleQuestions {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text("Phát hiện có câu khác bị dính trong nội dung này")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Tách thành 2 câu ngay") {
                                if let (q1, q2) = draft.splitIfMultiple() {
                                    if let onSplit {
                                        onSplit(q1, q2)
                                        dismiss()
                                    } else {
                                        draft = q1
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .font(.caption)
                        }
                    }
                }

                Section("Nội dung câu hỏi (Stem)") {
                    TextEditor(text: $draft.stem).frame(minHeight: 120)
                }

                if draft.type == .multipleChoice {
                    Section("Phương án lựa chọn") {
                        ForEach(draft.options.indices, id: \.self) { index in
                            HStack {
                                TextField("Phương án \(index + 1)", text: optionBinding(index))
                                Button(role: .destructive) {
                                    draft.options.remove(at: index)
                                } label: {
                                    Image(systemName: "trash").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        HStack {
                            Button("+ Thêm phương án") {
                                let labels = ["A", "B", "C", "D", "E", "F", "G", "H"]
                                let label = labels.indices.contains(draft.options.count) ? labels[draft.options.count] : "\(draft.options.count + 1)"
                                draft.options.append("\(label). ")
                            }
                            .buttonStyle(.bordered)

                            if draft.options.count != 4 {
                                Button("Tự động tách A, B, C, D") {
                                    autoSplitOptions()
                                }
                                .buttonStyle(.bordered)
                                .tint(.blue)
                            }
                        }
                        Picker("Đáp án đúng", selection: answerBinding) {
                            Text("Chưa chọn").tag("")
                            let pool = ["A", "B", "C", "D", "E", "F", "G", "H"]
                            let labels = Array(pool.prefix(max(4, min(pool.count, draft.options.count))))
                            ForEach(labels, id: \.self) { Text($0).tag($0) }
                        }
                    }
                } else if draft.type == .trueFalse {
                    Section("Mệnh đề Đúng / Sai") {
                        ForEach(draft.assertions.indices, id: \.self) { index in
                            HStack {
                                Toggle("Mệnh đề \(index + 1) đúng", isOn: trueFalseBinding(index))
                                TextField("Nội dung", text: assertionBinding(index))
                            }
                        }
                        Button("+ Thêm mệnh đề") {
                            let labels = ["a", "b", "c", "d", "e", "f", "g", "h"]
                            let label = labels.indices.contains(draft.assertions.count) ? labels[draft.assertions.count] : "\(draft.assertions.count + 1)"
                            draft.assertions.append("\(label)) ")
                        }
                        .buttonStyle(.bordered)
                    }
                } else if draft.type == .shortAnswer {
                    Section("Đáp án trả lời ngắn") {
                        HStack {
                            Text("Đáp án:")
                                .foregroundStyle(.red)
                                .fontWeight(.semibold)
                            TextField("Ví dụ: 44, 0,13, 900...", text: $draft.answerText)
                                .textFieldStyle(.roundedBorder)
                                .foregroundStyle(.red)
                                .fontWeight(.medium)
                        }
                    }
                } else {
                    Section("Câu hỏi tự luận") {
                        Text("Câu hỏi tự luận không dùng bảng đáp án trắc nghiệm. Nội dung chi tiết các ý (a, b...) được lưu đầy đủ ở phần thân câu hỏi (Stem).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Rà soát câu \(draft.number)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        var updated = draft
                        let stemOrStructureChanged = updated.stem != originalDraft.stem ||
                            updated.type != originalDraft.type ||
                            updated.part != originalDraft.part
                        let optionsOrAssertionsChanged = updated.options != originalDraft.options ||
                            updated.assertions != originalDraft.assertions
                        if stemOrStructureChanged {
                            updated.hasStemEdits = true
                            updated.hasContentEdits = true
                        } else if optionsOrAssertionsChanged {
                            updated.hasContentEdits = true
                        }
                        onSave(updated)
                        dismiss()
                    }
                }
            }
        }
        .frame(minWidth: 640, minHeight: 520)
    }

    private func autoSplitOptions() {
        let combined = draft.options.joined(separator: "    ")
        let extracted = WordImportService.extractMultipleChoiceOptions(from: combined, markedTexts: [])
        if extracted.count >= 2 {
            draft.options = extracted.map(\.fullOption)
            return
        }
        let stem = draft.stem
        if let optionStartRegex = try? NSRegularExpression(pattern: #"(?:^|\n|\s{2,})A\s*[:.]\s*"#),
           let firstMatch = optionStartRegex.firstMatch(in: stem, range: NSRange(stem.startIndex..<stem.endIndex, in: stem)),
           let matchRange = Range(firstMatch.range, in: stem) {
            let optionTail = String(stem[matchRange.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let extractedFromTail = WordImportService.extractMultipleChoiceOptions(from: optionTail, markedTexts: [])
            if extractedFromTail.count >= 2 {
                draft.options = extractedFromTail.map(\.fullOption)
                draft.stem = String(stem[..<matchRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                return
            }
        }
        let extractedFromStem = WordImportService.extractMultipleChoiceOptions(from: draft.stem, markedTexts: [])
        if extractedFromStem.count >= 2 {
            draft.options = extractedFromStem.map(\.fullOption)
        }
    }

    private func optionBinding(_ index: Int) -> Binding<String> {
        Binding(get: {
            draft.options.indices.contains(index) ? draft.options[index] : ""
        }, set: {
            if draft.options.indices.contains(index) { draft.options[index] = $0 }
        })
    }

    private func assertionBinding(_ index: Int) -> Binding<String> {
        Binding(get: {
            draft.assertions.indices.contains(index) ? draft.assertions[index] : ""
        }, set: {
            if draft.assertions.indices.contains(index) { draft.assertions[index] = $0 }
        })
    }

    private var answerBinding: Binding<String> {
        Binding(get: {
            draft.answerText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        }, set: { draft.answerText = $0 })
    }

    private func trueFalseBinding(_ index: Int) -> Binding<Bool> {
        let pool = ["a", "b", "c", "d", "e", "f", "g", "h"]
        let label = pool.indices.contains(index) ? pool[index] : String(index + 1)
        return Binding(get: {
            markedTrueFalseLabels.contains(label)
        }, set: { isMarked in
            var labels = markedTrueFalseLabels
            if isMarked { labels.insert(label) } else { labels.remove(label) }
            draft.answerText = labels.sorted().joined(separator: ", ")
        })
    }

    private var markedTrueFalseLabels: Set<String> {
        Set(draft.answerText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
    }
}
