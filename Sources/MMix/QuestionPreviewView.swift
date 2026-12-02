import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct QuestionPreviewView: View {
    let question: Question
    var onEdit: (() -> Void)? = nil
    @State private var mode = PreviewMode.student
    @State private var message = ""

    enum PreviewMode: String, CaseIterable {
        case student = "Làm bài"
        case answerKey = "Đáp án"
        case full = "Đầy đủ"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Picker("Chế độ", selection: $mode) {
                    ForEach(PreviewMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if let onEdit {
                    Button("Sửa câu hỏi", systemImage: "pencil") { onEdit() }
                }
                Button("Xuất Word", systemImage: "doc") { exportDocx() }
                Button("Xuất PDF", systemImage: "doc.richtext") { exportPDF() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(question.stem).font(.headline)
                    ForEach(question.mediaAssets.sorted { $0.orderIndex < $1.orderIndex }) { asset in
                        if let image = NSImage(contentsOfFile: asset.relativePath) {
                            Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                        }
                    }
                    switch question.type {
                    case .multipleChoice:
                        ForEach(question.options.sorted { $0.orderIndex < $1.orderIndex }) { option in
                            Text("\(option.label). \(option.content)").underline(mode == .answerKey && option.isCorrect)
                        }
                    case .trueFalse:
                        ForEach(question.assertions.sorted { $0.orderIndex < $1.orderIndex }) { assertion in
                            Text("\(assertion.label)) \(assertion.content)").underline(mode == .answerKey && assertion.isCorrect)
                        }
                    case .shortAnswer:
                        if mode != .student, let answer = question.shortAnswer {
                            Text("Đáp án: \(answer.answerText)")
                                .foregroundStyle(mode == .answerKey ? .red : .primary)
                        }
                    case .essay:
                        EmptyView()
                    }
                    if mode == .full && !question.explanation.isEmpty { Text("Giải thích: \(question.explanation)").foregroundStyle(.secondary) }
                    if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
    }

    private func exportDocx() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "\(question.code).docx"; panel.allowedContentTypes = [UTType(filenameExtension: "docx") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try QuestionExportService.exportDocx(question: question, includeAnswerKey: mode != .student, to: url); message = "Đã xuất Word." } catch { message = error.localizedDescription }
    }

    private func exportPDF() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "\(question.code).pdf"; panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try QuestionExportService.exportPDF(question: question, includeAnswerKey: mode != .student, to: url); message = "Đã xuất PDF." } catch { message = error.localizedDescription }
    }
}
