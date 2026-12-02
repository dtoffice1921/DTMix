import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import AppKit

@MainActor
final class MMixAppState: ObservableObject {
    static let shared = MMixAppState()
    @Published var pendingExternalURL: URL?
    var activeWorkingDirectory: URL?

    func cleanupWorkingDirectory() {
        if let dir = activeWorkingDirectory {
            try? FileManager.default.removeItem(at: dir)
            activeWorkingDirectory = nil
        }
    }
}

@main
@MainActor
struct MMixApp {
    static func main() {
        let application = NSApplication.shared
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            application.applicationIconImage = icon
        }
        let delegate = MMixApplicationDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.activate(ignoringOtherApps: true)
        application.run()
    }
}

@MainActor
private final class MMixApplicationDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        MMixAppState.shared.cleanupWorkingDirectory()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if let window {
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
            } else {
                setupWindow()
            }
        } else {
            window?.makeKeyAndOrderFront(nil)
            window?.orderFrontRegardless()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let first = urls.first else { return }
        MMixAppState.shared.pendingExternalURL = first
        if window == nil {
            setupWindow()
        }
    }

    private func setupWindow() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            existing.orderFrontRegardless()
            return
        }
        let schema = Schema([
            CurriculumNode.self,
            SourceDocument.self,
            Question.self,
            QuestionOption.self,
            QuestionAssertion.self,
            ShortAnswer.self,
            MediaAsset.self,
            Exam.self,
            MatrixCell.self,
            ExamQuestion.self
        ])
        let container: ModelContainer
        if let persistent = try? ModelContainer(for: schema) {
            container = persistent
        } else if let fallback = try? ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]) {
            container = fallback
        } else {
            let alert = NSAlert()
            alert.messageText = "DTMix không thể khởi tạo dữ liệu"
            alert.informativeText = "Không thể tạo vùng lưu trữ tạm cho ứng dụng."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let rootView = ContentView()
            .frame(minWidth: 980, minHeight: 640)
            .tint(MMixTheme.coral)
            .modelContainer(container)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "DTMix"
        window.appearance = NSAppearance(named: .aqua)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: rootView)
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        self.window = window
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case overview
    case questionBank
    case wordImport
    case examBuilder
    case createdExams
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Tổng quan"
        case .questionBank: "Ngân hàng câu hỏi"
        case .wordImport: "Nhập Word"
        case .examBuilder: "Tạo đề"
        case .createdExams: "Đề đã tạo"
        case .settings: "Cài đặt"
        }
    }

    var icon: String {
        switch self {
        case .overview: "rectangle.grid.2x2"
        case .questionBank: "books.vertical"
        case .wordImport: "doc.badge.plus"
        case .examBuilder: "square.and.pencil"
        case .createdExams: "folder"
        case .settings: "gearshape"
        }
    }
}

struct ContentView: View {
    var body: some View {
        MixerWorkspaceView()
    }
}

struct OverviewView: View {
    @Query private var questions: [Question]
    @Query private var exams: [Exam]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            PageHeader(title: "Tổng quan", subtitle: "Không gian làm việc của MMix")
            HStack(spacing: 16) {
                SummaryCard(title: "Câu hỏi", value: "\(questions.count)", detail: questions.isEmpty ? "Chưa có dữ liệu" : "Trong ngân hàng")
                SummaryCard(title: "Đề đã tạo", value: "\(exams.count)", detail: exams.isEmpty ? "Chưa có dữ liệu" : "Đề đã lưu")
                SummaryCard(title: "Cần rà soát", value: "\(questions.filter { $0.answerStatus != .complete }.count)", detail: "Thiếu hoặc cần kiểm tra đáp án")
            }
            ContentUnavailableView("MMix đã sẵn sàng", systemImage: "books.vertical", description: Text("Hãy bắt đầu bằng cách nhập một file Word hoặc thêm câu hỏi đầu tiên."))
            Spacer()
        }
        .padding(32)
    }
}

struct QuestionBankView: View {
    private enum ActiveSheet: Identifiable {
        case create(QuestionType)
        case edit(Question)

        var id: String {
            switch self {
            case .create(let type): "create-\(type.rawValue)"
            case .edit(let question): "edit-\(question.id.uuidString)"
            }
        }
    }

    @Query(sort: \Question.updatedAt, order: .reverse) private var questions: [Question]
    @State private var activeSheet: ActiveSheet?
    @State private var searchText = ""
    @State private var selectedGrade = 0
    @State private var selectedDifficulty = ""
    @State private var selectedType = ""
    @State private var selectedAnswerStatus = ""
    @State private var previewQuestion: Question?

    private var filteredQuestions: [Question] {
        let query = searchText.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return questions.filter { question in
            let matchesGrade = selectedGrade == 0 || question.grade == selectedGrade
            let matchesDifficulty = selectedDifficulty.isEmpty || question.difficultyRawValue == selectedDifficulty
            let matchesType = selectedType.isEmpty || question.typeRawValue == selectedType
            let matchesAnswer = selectedAnswerStatus.isEmpty || question.answerStatusRawValue == selectedAnswerStatus
            guard matchesGrade && matchesDifficulty && matchesType && matchesAnswer else { return false }
            return query.isEmpty || searchableText(for: question).contains(query)
        }
    }

    private func searchableText(for question: Question) -> String {
        var values = [question.code, question.stem, question.explanation, question.curriculum?.title ?? ""]
        values.append(contentsOf: question.options.map { $0.content })
        values.append(contentsOf: question.assertions.map { $0.content })
        values.append(contentsOf: question.tags)
        return values.joined(separator: " ").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Ngân hàng câu hỏi", subtitle: "Tìm kiếm, lọc và xem trước câu hỏi")
            questionToolbar
            questionResults
        }
        .padding(32)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .create(let type):
                switch type {
                case .multipleChoice: QuestionEditorView(question: nil)
                case .trueFalse: TrueFalseEditorView(question: nil)
                case .shortAnswer, .essay: ShortAnswerEditorView(question: nil)
                }
            case .edit(let question):
                switch question.type {
                case .multipleChoice: QuestionEditorView(question: question)
                case .trueFalse: TrueFalseEditorView(question: question)
                case .shortAnswer, .essay: ShortAnswerEditorView(question: question)
                }
            }
        }
    }

    private var questionToolbar: some View {
        HStack {
            TextField("Tìm câu hỏi, nguồn, từ khóa…", text: $searchText)
                .textFieldStyle(.roundedBorder)
            Menu("Thêm câu hỏi", systemImage: "plus") {
                Button("Một đáp án") { activeSheet = .create(.multipleChoice) }
                Button("Đúng / Sai") { activeSheet = .create(.trueFalse) }
                Button("Trả lời ngắn") { activeSheet = .create(.shortAnswer) }
            }
            .menuStyle(.borderedButton)
        }
    }

    @ViewBuilder
    private var questionResults: some View {
        HStack(spacing: 16) {
            FilterPanel(selectedGrade: $selectedGrade, selectedDifficulty: $selectedDifficulty, selectedType: $selectedType, selectedAnswerStatus: $selectedAnswerStatus, clearFilters: clearFilters)
            if questions.isEmpty {
                ContentUnavailableView("Chưa có câu hỏi", systemImage: "questionmark.text.page", description: Text("Nhập câu hỏi từ Word hoặc dùng nút Thêm câu hỏi."))
            } else if filteredQuestions.isEmpty {
                ContentUnavailableView("Không có kết quả", systemImage: "line.3.horizontal.decrease.circle", description: Text("Thử bỏ bớt điều kiện tìm kiếm hoặc bộ lọc."))
            } else {
                questionListAndPreview
            }
        }
    }

    private var questionListAndPreview: some View {
        HStack(spacing: 0) {
            List(filteredQuestions) { question in
                QuestionRow(question: question, preview: { previewQuestion = question }, edit: { edit(question) })
            }
            .frame(minWidth: 350, maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            previewQuestionView
        }
    }

    @ViewBuilder
    private var previewQuestionView: some View {
        if let previewQuestion {
            QuestionPreviewView(question: previewQuestion, onEdit: { edit(previewQuestion) })
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView("Chọn một câu hỏi", systemImage: "eye", description: Text("Phần xem trước sẽ hiển thị ở đây."))
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func clearFilters() {
        searchText = ""
        selectedGrade = 0
        selectedDifficulty = ""
        selectedType = ""
        selectedAnswerStatus = ""
    }

    private func edit(_ question: Question) {
        activeSheet = .edit(question)
    }
}

private struct QuestionRow: View {
    let question: Question
    let preview: () -> Void
    let edit: () -> Void
    @State private var lastTap = Date.distantPast

    var body: some View {
        Button(action: handleTap) {
            HStack {
                VStack(alignment: .leading) {
                    Text(question.code).font(.caption).foregroundStyle(.secondary)
                    Text(question.stem).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "pencil").foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func handleTap() {
        let now = Date()
        if now.timeIntervalSince(lastTap) < 0.45 {
            edit()
            lastTap = .distantPast
        } else {
            preview()
            lastTap = now
        }
    }
}

private struct ImportedDraftRow: View {
    let draft: ImportedQuestionDraft
    let isSelected: Bool
    let toggle: () -> Void
    let edit: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: toggle) {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(draft.part) · Câu \(draft.number)").font(.caption).foregroundStyle(.secondary)
                    Text(draft.stem).lineLimit(2)
                    if let warning = draft.warning { Label(warning, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                    if !draft.mediaFileNames.isEmpty { Label("\(draft.mediaFileNames.count) hình/tệp đính kèm", systemImage: "photo").font(.caption).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Text(draft.type.title).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct WordImportView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var fileName = ""
    @State private var fileURL: URL?
    @State private var selectedGrade = 12
    @State private var drafts: [ImportedQuestionDraft] = []
    @State private var selectedIDs = Set<UUID>()
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var editingDraft: ImportedQuestionDraft?
    @State private var showingDraftEditor = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Nhập từ Word", subtitle: "Phân tích, rà soát và phân loại trước khi lưu")
            importToolbar
            importContent
        }
        .padding(32)
        .alert("Không thể nhập file", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("Đóng", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
        .alert("Đã nhập câu hỏi", isPresented: Binding(get: { successMessage != nil }, set: { if !$0 { successMessage = nil } })) {
            Button("OK", role: .cancel) { successMessage = nil }
        } message: { Text(successMessage ?? "") }
        .sheet(isPresented: $showingDraftEditor) {
            if let editingDraft {
                ImportedDraftEditorView(draft: editingDraft) { updatedDraft in
                    if let index = drafts.firstIndex(where: { $0.id == updatedDraft.id }) {
                        drafts[index] = updatedDraft
                    }
                }
            }
        }
    }

    private func chooseWordFile() {
        let panel = NSOpenPanel()
        panel.title = "Chọn đề thi Word (.docx)"
        panel.prompt = "Mở"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        if let docxType = UTType(filenameExtension: "docx") {
            panel.allowedContentTypes = [docxType]
        }

        if panel.runModal() == .OK, let selectedURL = panel.url {
            parse(url: selectedURL)
        }
    }

    private var importToolbar: some View {
        HStack {
            Button("Chọn file Word", systemImage: "doc.badge.plus") { chooseWordFile() }
            if !fileName.isEmpty {
                Text(fileName).foregroundStyle(.secondary)
                Spacer()
                Picker("Khối", selection: $selectedGrade) {
                    ForEach(9...12, id: \.self) { Text("Lớp \($0)").tag($0) }
                }
                .frame(width: 130)
            }
        }
    }

    @ViewBuilder
    private var importContent: some View {
        if drafts.isEmpty {
            ContentUnavailableView("Chưa chọn file Word", systemImage: "doc.badge.plus", description: Text("Chọn file .docx để MMix phân tích và hiển thị bản rà soát."))
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Đã nhận diện \(drafts.count) câu · Chọn \(selectedIDs.count) câu").foregroundStyle(.secondary)
                    Spacer()
                    Button("Chọn tất cả") { selectedIDs = Set(drafts.map(\.id)) }
                    Button("Bỏ chọn") { selectedIDs.removeAll() }
                    Button("Lưu vào ngân hàng") { importSelected() }.buttonStyle(.borderedProminent).disabled(selectedIDs.isEmpty)
                }
                List(drafts) { draft in
                    ImportedDraftRow(draft: draft, isSelected: selectedIDs.contains(draft.id), toggle: { toggle(draft) }, edit: { editingDraft = draft; showingDraftEditor = true })
                }
            }
        }
    }

    private func toggle(_ draft: ImportedQuestionDraft) {
        if selectedIDs.contains(draft.id) { selectedIDs.remove(draft.id) } else { selectedIDs.insert(draft.id) }
    }

    private func parse(url: URL) {
        let accessGranted = url.startAccessingSecurityScopedResource()
        defer { if accessGranted { url.stopAccessingSecurityScopedResource() } }
        do {
            let result = try WordImportService.parse(url: url)
            fileName = url.lastPathComponent
            fileURL = url
            drafts = result.drafts
            selectedIDs = Set(result.drafts.map(\.id))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func importSelected() {
        let source = SourceDocument(fileName: fileName, filePath: fileURL?.path)
        modelContext.insert(source)
        for draft in drafts where selectedIDs.contains(draft.id) {
            let question = Question(code: "MMX-\(selectedGrade)-" + String(UUID().uuidString.prefix(6)).uppercased(), grade: selectedGrade, type: draft.type, stem: draft.stem)
            question.source = source
            question.answerStatus = draft.warning == nil ? .complete : .missing
            modelContext.insert(question)

            if let fileURL, let mediaDirectory = try? WordImportService.defaultMediaDirectory(for: fileName), let mediaPaths = try? WordImportService.extractMedia(from: fileURL, entries: draft.mediaFileNames, to: mediaDirectory) {
                for path in mediaPaths {
                    let asset = MediaAsset(relativePath: path, mediaType: "image", orderIndex: question.mediaAssets.count)
                    asset.question = question
                    question.mediaAssets.append(asset)
                }
            }

            switch draft.type {
            case .multipleChoice:
                let answerLabel = draft.answerText.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() }
                for (index, content) in draft.options.enumerated() {
                    let label = ["A", "B", "C", "D"].indices.contains(index) ? ["A", "B", "C", "D"][index] : "\(index + 1)"
                    let option = QuestionOption(label: label, content: content, orderIndex: index, isCorrect: label == answerLabel)
                    option.question = question
                    question.options.append(option)
                }
            case .trueFalse:
                let correctLabels = Set(draft.answerText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
                for (index, content) in draft.assertions.enumerated() {
                    let label = ["a", "b", "c", "d"].indices.contains(index) ? ["a", "b", "c", "d"][index] : "\(index + 1)"
                    let assertion = QuestionAssertion(label: label, content: content, orderIndex: index, isCorrect: correctLabels.contains(label))
                    assertion.question = question
                    question.assertions.append(assertion)
                }
            case .shortAnswer:
                let answer = ShortAnswer(answerText: draft.answerText)
                answer.question = question
                question.shortAnswer = answer
            case .essay:
                break
            }
        }
        try? modelContext.save()
        successMessage = "Đã lưu \(selectedIDs.count) câu vào ngân hàng. Các câu thiếu đáp án được giữ ở trạng thái cần rà soát."
    }
}

struct SettingsView: View {
    @Query private var questions: [Question]
    @Query private var exams: [Exam]
    @State private var backupMessage = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Thư viện MMix") {
                    LabeledContent("Trạng thái", value: questions.isEmpty && exams.isEmpty ? "Chưa có dữ liệu" : "\(questions.count) câu hỏi · \(exams.count) đề")
                    Button("Mở thư mục dữ liệu…") {
                        if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
                            NSWorkspace.shared.open(appSupport)
                        }
                    }
                    Button("Sao lưu ngay…") { backupLibrary() }
                    if !backupMessage.isEmpty {
                        Text(backupMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Danh mục") {
                    NavigationLink("Quản lý chủ đề") {
                        CurriculumCatalogView()
                    }
                    LabeledContent("Khối", value: "9, 10, 11, 12")
                    LabeledContent("Mức độ", value: "Nhận biết, Thông hiểu, Vận dụng")
                }
            }
            .formStyle(.grouped)
            .padding(32)
            .navigationTitle("Cài đặt")
        }
    }

    private func backupLibrary() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MMix-Backup.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        struct BackupPayload: Codable {
            let exportedAt: Date
            let questionCount: Int
            let examCount: Int
            let questionCodes: [String]
            let examTitles: [String]
        }

        let payload = BackupPayload(
            exportedAt: .now,
            questionCount: questions.count,
            examCount: exams.count,
            questionCodes: questions.map(\.code),
            examTitles: exams.map(\.title)
        )
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(payload)
            try data.write(to: url, options: .atomic)
            backupMessage = "Đã sao lưu thông tin \(questions.count) câu hỏi và \(exams.count) đề."
        } catch {
            backupMessage = "Không thể sao lưu: \(error.localizedDescription)"
        }
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.largeTitle.weight(.semibold))
            Text(subtitle).foregroundStyle(.secondary)
        }
    }
}

private struct SummaryCard: View {
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.system(size: 28, weight: .semibold))
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct FilterPanel: View {
    @Binding var selectedGrade: Int
    @Binding var selectedDifficulty: String
    @Binding var selectedType: String
    @Binding var selectedAnswerStatus: String
    let clearFilters: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bộ lọc").font(.headline)
            Picker("Khối", selection: $selectedGrade) {
                Text("Tất cả").tag(0)
                ForEach(9...12, id: \.self) { Text("Lớp \($0)").tag($0) }
            }
            Picker("Mức độ", selection: $selectedDifficulty) {
                Text("Tất cả").tag("")
                ForEach(QuestionDifficulty.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
            }
            Picker("Dạng câu", selection: $selectedType) {
                Text("Tất cả").tag("")
                ForEach(QuestionType.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            Picker("Đáp án", selection: $selectedAnswerStatus) {
                Text("Tất cả").tag("")
                ForEach(AnswerStatus.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
            }
            Button("Xóa bộ lọc", action: clearFilters)
            Spacer()
        }
        .frame(width: 210, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
    }
}
