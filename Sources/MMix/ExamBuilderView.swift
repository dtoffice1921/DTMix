import SwiftUI
import SwiftData
import Foundation
import AppKit

private struct QuestionSnapshot: Codable {
    let code: String
    let grade: Int
    let type: String
    let difficulty: String
    let stem: String
    let options: [SnapshotOption]
    let assertions: [SnapshotAssertion]
    let shortAnswer: String?
    let mediaPaths: [String]

    init(question: Question) {
        code = question.code
        grade = question.grade
        type = question.typeRawValue
        difficulty = question.difficultyRawValue
        stem = question.stem
        options = question.options.sorted { $0.orderIndex < $1.orderIndex }.map { SnapshotOption(label: $0.label, content: $0.content, isCorrect: $0.isCorrect) }
        assertions = question.assertions.sorted { $0.orderIndex < $1.orderIndex }.map { SnapshotAssertion(label: $0.label, content: $0.content, isCorrect: $0.isCorrect) }
        shortAnswer = question.shortAnswer?.answerText
        mediaPaths = question.mediaAssets.sorted { $0.orderIndex < $1.orderIndex }.map(\.relativePath)
    }
}

private struct SnapshotOption: Codable {
    let label: String
    let content: String
    let isCorrect: Bool
}

private struct SnapshotAssertion: Codable {
    let label: String
    let content: String
    let isCorrect: Bool
}

struct ExamBuilderView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CurriculumNode.title) private var curriculum: [CurriculumNode]
    @State private var title = "Đề kiểm tra Vật lí"
    @State private var grade = 12
    @State private var duration = 50
    @State private var academicYear = "2026–2027"
    @State private var cells: [MatrixDraftCell] = [MatrixDraftCell()]
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Tạo đề", subtitle: "Lập ma trận, chọn câu và khóa đề gốc")
            Form {
                Section("Thông tin đề") {
                    TextField("Tên đề", text: $title)
                    Picker("Khối", selection: $grade) {
                        ForEach(9...12, id: \.self) { Text("Khối \($0)").tag($0) }
                    }
                    HStack {
                        Stepper("Thời gian: \(duration) phút", value: $duration, in: 15...180, step: 5)
                        TextField("Năm học", text: $academicYear)
                            .frame(width: 130)
                    }
                }
                Section {
                    HStack {
                        Text("Ma trận câu hỏi").font(.headline)
                        Spacer()
                        Button("Thêm dòng", systemImage: "plus") { cells.append(MatrixDraftCell()) }
                    }
                    ForEach($cells) { $cell in
                        MatrixDraftRow(cell: $cell, topics: curriculum.filter { $0.grade == grade }) {
                            cells.removeAll { $0.id == cell.id }
                        }
                    }
                    if cells.isEmpty {
                        Text("Chưa có dòng ma trận. Thêm ít nhất một dòng để tạo đề.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Ma trận")
                } footer: {
                    Text("Mỗi dòng xác định chủ đề, mức độ, dạng câu và số lượng câu cần lấy. Việc trộn mã đề sẽ dùng đề gốc đã khóa làm nguồn.")
                }
                Section {
                    HStack {
                        Button("Lưu đề nháp", systemImage: "square.and.arrow.down") { saveExam() }
                            .buttonStyle(.borderedProminent)
                        if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .padding(32)
    }

    private func saveExam() {
        let exam = Exam(title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Đề kiểm tra Vật lí" : title, grade: grade, durationMinutes: duration, academicYear: academicYear)
        for draft in cells where draft.requiredCount > 0 {
            let cell = MatrixCell(topic: draft.topic, difficulty: draft.difficulty, questionType: draft.questionType, requiredCount: draft.requiredCount, pointsPerQuestion: draft.pointsPerQuestion)
            cell.partRawValue = draft.part.rawValue
            cell.exam = exam
            exam.matrixCells.append(cell)
        }
        modelContext.insert(exam)
        try? modelContext.save()
        message = "Đã lưu đề nháp. Bước tiếp theo là chọn câu phù hợp từ ngân hàng."
    }
}

private struct MatrixDraftCell: Identifiable {
    let id = UUID()
    var topic = "Tất cả chủ đề"
    var difficulty = QuestionDifficulty.nhậnBiết
    var questionType = QuestionType.multipleChoice
    var requiredCount = 1
    var part = ExamPart.part1
    var pointsPerQuestion = 1.0
}

private struct MatrixDraftRow: View {
    @Binding var cell: MatrixDraftCell
    let topics: [CurriculumNode]
    let onDelete: () -> Void

    var body: some View {
        HStack {
            Picker("Phần", selection: $cell.part) {
                ForEach(ExamPart.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Chủ đề", selection: $cell.topic) {
                Text("Tất cả chủ đề").tag("Tất cả chủ đề")
                ForEach(topics) { Text($0.title).tag($0.title) }
            }
            Picker("Mức độ", selection: $cell.difficulty) {
                ForEach(QuestionDifficulty.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Picker("Dạng", selection: $cell.questionType) {
                ForEach(QuestionType.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Stepper("\(cell.requiredCount) câu", value: $cell.requiredCount, in: 1...50)
            TextField("Điểm/câu", value: $cell.pointsPerQuestion, format: .number.precision(.fractionLength(0...2)))
                .frame(width: 90)
            Button("Xóa", systemImage: "trash", action: onDelete)
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
        }
    }
}

struct CreatedExamsView: View {
    @Query(sort: \Exam.createdAt, order: .reverse) private var exams: [Exam]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Đề đã tạo", subtitle: "Đề gốc, bản nháp và các bản xuất")
            if exams.isEmpty {
                ContentUnavailableView("Chưa có đề", systemImage: "folder", description: Text("Các đề đã lưu sẽ xuất hiện ở đây."))
            } else {
                List(exams) { exam in
                    NavigationLink {
                        ExamDetailView(exam: exam)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(exam.title).font(.headline)
                            Text("Khối \(exam.grade) · \(exam.durationMinutes) phút · \(exam.matrixCells.count) dòng ma trận · \(exam.statusRawValue)")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.inset)
            }
            Spacer()
        }
        .padding(32)
    }
}

struct ExamDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Question.code) private var questions: [Question]
    @Bindable var exam: Exam
    @State private var message = ""

    var body: some View {
        List {
            Section {
                HStack {
                    VStack(alignment: .leading) {
                        Text(exam.title).font(.title2.bold())
                        Text("Khối \(exam.grade) · \(exam.durationMinutes) phút · \(exam.examQuestions.count) câu đã chọn")
                            .foregroundStyle(.secondary)
                        Text("Tổng điểm hiện tại: \(exam.examQuestions.reduce(0) { $0 + $1.points }, specifier: "%.2f")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(exam.statusRawValue == "Đã khóa" ? "Đã khóa" : "Khóa đề gốc", systemImage: "lock") {
                        exam.statusRawValue = "Đã khóa"
                        exam.finalizedAt = .now
                        try? modelContext.save()
                    }
                    .disabled(exam.statusRawValue == "Đã khóa" || exam.examQuestions.isEmpty)
                    if exam.statusRawValue == "Đã khóa" {
                        NavigationLink {
                            ExamMixerView(exam: exam)
                        } label: {
                            Label("Chuẩn bị trộn mã", systemImage: "shuffle")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            ForEach(exam.matrixCells.sorted(by: { $0.topic < $1.topic })) { cell in
                let selected = exam.examQuestions.filter { $0.partRawValue == cell.partRawValue && $0.question?.id != nil && matches($0.question!, cell: cell) }
                let candidates = questions.filter { question in
                    matches(question, cell: cell) && !exam.examQuestions.contains(where: { examQuestion in examQuestion.question?.id == question.id })
                }
                Section {
                    HStack {
                        Text("Đã chọn: \(selected.count)/\(cell.requiredCount)")
                            .foregroundStyle(selected.count == cell.requiredCount ? .green : .orange)
                        Spacer()
                        Text("Có thể chọn: \(candidates.count)").foregroundStyle(.secondary)
                    }
                    ForEach(selected) { examQuestion in
                        HStack {
                            Text(examQuestion.question?.code ?? "").font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(examQuestion.question?.stem ?? "").lineLimit(1)
                            Spacer()
                            if exam.statusRawValue != "Đã khóa" {
                                Button("Bỏ", systemImage: "minus.circle") {
                                    remove(examQuestion)
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.red)
                            }
                        }
                    }
                    ForEach(candidates) { question in
                        HStack {
                            Text(question.code).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(question.stem).lineLimit(2)
                            Spacer()
                            Button("Chọn") { add(question, part: ExamPart(rawValue: cell.partRawValue) ?? .part1, points: cell.pointsPerQuestion) }
                                .disabled(exam.statusRawValue == "Đã khóa" || selected.count >= cell.requiredCount)
                        }
                    }
                    if candidates.isEmpty && selected.count < cell.requiredCount {
                        Text("Không có câu phù hợp trong ngân hàng.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("\(cell.topic) · \(cell.difficultyRawValue) · \(QuestionType(rawValue: cell.questionTypeRawValue)?.title ?? cell.questionTypeRawValue)")
                }
            }
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        }
        .navigationTitle("Chọn câu cho đề")
    }

    private func matches(_ question: Question, cell: MatrixCell) -> Bool {
        question.grade == exam.grade && question.typeRawValue == cell.questionTypeRawValue && question.difficultyRawValue == cell.difficultyRawValue && (cell.topic == "Tất cả chủ đề" || question.curriculum?.title == cell.topic)
    }

    private func add(_ question: Question, part: ExamPart, points: Double) {
        guard exam.statusRawValue != "Đã khóa" else { return }
        let item = ExamQuestion(position: exam.examQuestions.count + 1, points: points, question: question, part: part)
        item.sourceRevision = Int(question.updatedAt.timeIntervalSince1970)
        if let data = try? JSONEncoder().encode(QuestionSnapshot(question: question)) {
            item.snapshotJSON = String(decoding: data, as: UTF8.self)
        }
        item.exam = exam
        exam.examQuestions.append(item)
        exam.totalPoints = exam.examQuestions.reduce(0) { $0 + $1.points }
        question.usageCount += 1
        question.lastUsedAt = .now
        try? modelContext.save()
        message = "Đã thêm \(question.code) vào đề gốc."
    }

    private func remove(_ item: ExamQuestion) {
        guard exam.statusRawValue != "Đã khóa" else { return }
        exam.examQuestions.removeAll { $0.id == item.id }
        for (idx, eq) in exam.examQuestions.sorted(by: { $0.position < $1.position }).enumerated() {
            eq.position = idx + 1
        }
        exam.totalPoints = exam.examQuestions.reduce(0) { $0 + $1.points }
        modelContext.delete(item)
        try? modelContext.save()
        message = "Đã gỡ câu khỏi đề gốc."
    }
}

struct ExamMixerView: View {
    let exam: Exam
    @State private var variantCount = 4
    @State private var firstCode = 101
    @State private var keepSections = true
    @State private var variants: [[ExamQuestion]] = []
    @State private var message = ""

    var body: some View {
        Form {
            Section("Đề gốc") {
                LabeledContent("Tên đề", value: exam.title)
                LabeledContent("Số câu", value: "\(exam.examQuestions.count)")
                LabeledContent("Trạng thái", value: exam.statusRawValue)
            }
            Section("Thiết lập mã đề") {
                HStack {
                    Text("Số mã:")
                    TextField("4", value: $variantCount, format: .number.grouping(.never))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 60)
                    Stepper("", value: $variantCount, in: 1...99)
                        .labelsHidden()
                }
                HStack {
                    Text("Mã bắt đầu:")
                    TextField("101", value: $firstCode, format: .number.grouping(.never))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                    Stepper("", value: $firstCode, in: 1...9999)
                        .labelsHidden()
                }
                Toggle("Giữ ranh giới Phần I–III khi xuất", isOn: $keepSections)
                Button("Tạo bản xem trước", systemImage: "shuffle") { buildPreview() }
                    .buttonStyle(.borderedProminent)
                Button("Xuất PDF mã đầu tiên", systemImage: "doc.richtext") { exportPreviewPDF() }
                    .disabled(variants.isEmpty)
                Button("Xuất toàn bộ mã + đáp án", systemImage: "square.and.arrow.up") { exportAllPDFs() }
                    .disabled(variants.isEmpty)
                Button("Xuất Word toàn bộ", systemImage: "doc") { exportAllWord() }
                    .disabled(variants.isEmpty)
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            }
            if !variants.isEmpty {
                Section("Bản xem trước") {
                    ForEach(Array(variants.enumerated()), id: \.offset) { index, questions in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Mã đề \(firstCode + index)").font(.headline)
                            Text(questions.map(\.questionCode).joined(separator: "  →  "))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            Section {
                Text("Bản xem trước chỉ thay đổi thứ tự câu. Bước xuất Word/PDF và đáp án cho từng mã sẽ được bổ sung sau khi chốt quy tắc trộn theo từng phần.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Trộn mã đề")
        .padding(24)
    }

    private func buildPreview() {
        let source = exam.examQuestions.sorted { $0.position < $1.position }
        guard source.count > 1 else {
            message = "Đề cần ít nhất hai câu để tạo mã khác nhau."
            variants = []
            return
        }
        variants = (0..<variantCount).map { offset in
            if keepSections {
                return ExamPart.allCases.enumerated().flatMap { partIndex, part in
                    var section = source.filter { $0.partRawValue == part.rawValue }
                    deterministicShuffle(&section, seed: firstCode + offset + partIndex * 97)
                    return section
                }
            } else {
                var result = source
                deterministicShuffle(&result, seed: firstCode + offset)
                return result
            }
        }
        message = keepSections ? "Đã tạo bản xem trước; quy tắc giữ ranh giới phần sẽ áp dụng khi xuất." : "Đã tạo bản xem trước toàn đề."
    }

    private func deterministicShuffle(_ values: inout [ExamQuestion], seed: Int) {
        var state = UInt64(abs(seed) + 1)
        guard values.count > 1 else { return }
        for index in stride(from: values.count - 1, through: 1, by: -1) {
            state = state &* 2862933555777941757 &+ 3037000493
            let target = Int(state % UInt64(index + 1))
            values.swapAt(index, target)
        }
    }

    private func exportPreviewPDF() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MMix-\(firstCode).pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try QuestionExportService.exportExamPDF(exam: exam, variants: variants, includeAnswerKey: false, to: url)
            message = "Đã xuất PDF mã đề \(firstCode)."
        } catch {
            message = "Không thể xuất PDF: \(error.localizedDescription)"
        }
    }

    private func exportAllPDFs() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Chọn thư mục xuất"
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        do {
            for (index, variant) in variants.enumerated() {
                let code = firstCode + index
                try QuestionExportService.exportExamPDF(exam: exam, variants: [variant], includeAnswerKey: false, to: directory.appendingPathComponent("MMix-\(code).pdf"))
                try QuestionExportService.exportExamPDF(exam: exam, variants: [variant], includeAnswerKey: true, to: directory.appendingPathComponent("MMix-\(code)-DapAn.pdf"))
            }
            message = "Đã xuất \(variants.count) mã đề và đáp án vào thư mục đã chọn."
        } catch {
            message = "Không thể xuất toàn bộ PDF: \(error.localizedDescription)"
        }
    }

    private func exportAllWord() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Chọn thư mục xuất"
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        do {
            for (index, variant) in variants.enumerated() {
                let code = firstCode + index
                try QuestionExportService.exportExamDocx(exam: exam, questions: variant, includeAnswerKey: false, to: directory.appendingPathComponent("MMix-\(code).docx"))
                try QuestionExportService.exportExamDocx(exam: exam, questions: variant, includeAnswerKey: true, to: directory.appendingPathComponent("MMix-\(code)-DapAn.docx"))
            }
            message = "Đã xuất Word cho \(variants.count) mã đề và đáp án."
        } catch {
            message = "Không thể xuất Word: \(error.localizedDescription)"
        }
    }
}

private extension ExamQuestion {
    var questionCode: String { question?.code ?? "(thiếu câu)" }
}
