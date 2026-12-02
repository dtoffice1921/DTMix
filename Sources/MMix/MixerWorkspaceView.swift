import SwiftUI
import UniformTypeIdentifiers

enum MMixTheme {
    static let coral = Color(red: 1.00, green: 0.25, blue: 0.35)
    static let orange = Color(red: 1.00, green: 0.48, blue: 0.24)
    static let pink = Color(red: 1.00, green: 0.19, blue: 0.42)
    static let ink = Color(red: 0.22, green: 0.24, blue: 0.30)
    static let canvas = Color(red: 0.97, green: 0.96, blue: 0.96)
    static let softCoral = Color(red: 1.00, green: 0.95, blue: 0.93)
    static let gradient = LinearGradient(colors: [orange, pink], startPoint: .leading, endPoint: .trailing)
}

struct MixerWorkspaceView: View {
    @ObservedObject private var appState = MMixAppState.shared
    @State private var isLoading = false
    @State private var sourceURL: URL?
    @State private var originalSourceURL: URL?
    @State private var sourceName = "Chưa chọn file"
    @State private var drafts: [ImportedQuestionDraft] = []
    @State private var message = "Kéo thả file .docx vào vùng bên dưới hoặc bấm Chọn tệp."
    @State private var isTargeted = false
    @State private var codeStart = 1201
    @State private var codeCount = 4
    @State private var keepPartOrder = true
    @State private var fitFourA4Pages = true
    @State private var part1Rule = 3
    @State private var part2Rule = 3
    @State private var part3Rule = 3
    @State private var part4Rule = 0
    @State private var variants: [MixedVariant] = []
    @State private var loadTask: Task<Void, Never>?
    @State private var loadGeneration = 0
    @State private var showingHelp = false
    @State private var errorAlertTitle = "Không thể đọc file"
    @State private var errorMessage: String?
    @State private var exportResult: ExportResultInfo?
    @State private var lastExportURL: URL?
    @State private var examTitle = "ĐỀ KIỂM TRA THƯỜNG XUYÊN LẦN 1"
    @State private var schoolName = "TRƯỜNG THCS VÀ THPT PHÚ TÂN"
    @State private var groupName = "TỔ LÝ - TIN"
    @State private var subjectName = "Vật lí"
    @State private var gradeName = ""
    @State private var academicYear = "2026 – 2027"
    @State private var durationText = "45"

    private var part4Count: Int { drafts.filter { $0.part == "Phần IV" }.count }
    private var canMix: Bool { !drafts.isEmpty && codeCount > 0 }

    var body: some View {
        Group {
            if drafts.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header
                        modeTabs
                        uploadCard
                        guideCard
                    }
                    .padding(32)
                }
            } else {
                importedWorkspace
            }
        }
        .background(MMixTheme.canvas)
        .tint(MMixTheme.coral)
        .overlay {
            if isLoading {
                ZStack {
                    Color.black.opacity(0.3).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView()
                            .controlSize(.large)
                        Text(message)
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .padding(28)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .shadow(color: .black.opacity(0.2), radius: 16)
                }
            }
        }
        .alert(errorAlertTitle, isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .sheet(isPresented: $showingHelp) {
            HelpView()
                .frame(width: 620, height: 480)
        }
        .sheet(item: $exportResult) { info in
            ExportSuccessModal(info: info) {
                exportResult = nil
            }
        }
        .onAppear {
            if let url = appState.pendingExternalURL {
                appState.pendingExternalURL = nil
                loadAsync(url: url)
            }
        }
        .onChange(of: appState.pendingExternalURL) { _, newURL in
            if let url = newURL {
                appState.pendingExternalURL = nil
                loadAsync(url: url)
            }
        }
    }

    private var importedWorkspace: some View {
        VStack(spacing: 0) {
            HStack {
                Text("DTMix – Trộn đề").font(.title2.bold())
                Spacer()
                if !variants.isEmpty {
                    Button {
                        exportPackageZip()
                    } label: {
                        Label("Xuất gói đề thi (TNMaker.zip)", systemImage: "shippingbox.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MMixTheme.pink)
                    .disabled(isLoading)
                }
                Text(sourceName).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                Button("Nạp file khác", systemImage: "arrow.triangle.2.circlepath") { chooseWordFile() }
                    .buttonStyle(.bordered)
                    .disabled(isLoading)
            }
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 15)
            .background(MMixTheme.gradient)
            Divider()
            HStack(spacing: 0) {
                inputPanel
                    .frame(width: 310)
                Divider()
                ExamPreviewPane(
                    drafts: $drafts,
                    sourceURL: sourceURL,
                    originalSourceURL: originalSourceURL,
                    onDraftsChanged: { updateVariantsIfGenerated() },
                    onDraftEdited: { oldDraft, newDraft in
                        syncVariantEdits(from: oldDraft, to: newDraft)
                    },
                    onDraftAnswerUpdated: { syncVariantAnswer(for: $0) }
                )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var inputPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Thông tin đề").font(.title3.bold())
                TextField("Tên kỳ kiểm tra", text: $examTitle)
                TextField("Trường / đơn vị", text: $schoolName)
                TextField("Tổ", text: $groupName)
                TextField("Môn", text: $subjectName)
                TextField("Lớp", text: $gradeName)
                TextField("Năm học", text: $academicYear)
                HStack {
                    Text("Thời gian")
                    Spacer()
                    TextField("45", text: $durationText)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 55)
                    Text("phút")
                        .foregroundStyle(.secondary)
                }
                Divider()
                Text("Thiết lập trộn").font(.title3.bold())
                Label(
                    drafts.contains { $0.type == .essay || $0.part.contains("Tự luận") }
                        ? "Mẫu xuất: trắc nghiệm và tự luận"
                        : "Mẫu xuất: trắc nghiệm",
                    systemImage: drafts.contains { $0.type == .essay || $0.part.contains("Tự luận") } ? "doc.text" : "checklist"
                )
                .foregroundStyle(.secondary)
                codeStartInput
                codeCountInput
                Toggle("Giữ nguyên vị trí phần", isOn: $keepPartOrder)
                Toggle("Ưu tiên mỗi mã ≤ 4 trang A4 (in A3)", isOn: $fitFourA4Pages)
                    .help("Dùng khổ A4 dọc và cùng một cỡ chữ cho mọi mã đề (ưu tiên 13 pt, tự giảm còn 12 pt nếu cần để đạt tối đa 4 trang mà không cắt nội dung).")
                MixRulePicker(title: "Phần I", value: $part1Rule)
                MixRulePicker(title: "Phần II", value: $part2Rule)
                MixRulePicker(title: "Phần III", value: $part3Rule)
                if part4Count > 0 {
                    MixRulePicker(title: "Phần IV", value: $part4Rule)
                }
                HStack {
                    Button("Tạo mã đề", systemImage: "shuffle") { createVariants() }
                        .buttonStyle(.borderedProminent)
                    Button("Đọc lại", systemImage: "arrow.clockwise") {
                        if let reloadTarget = originalSourceURL ?? sourceURL {
                            loadAsync(url: reloadTarget)
                        }
                    }
                        .buttonStyle(.bordered)
                        .disabled(isLoading)
                }
                if !variants.isEmpty {
                    Divider()
                    Text("Đã tạo \(variants.count) mã đề")
                        .font(.headline)
                        .foregroundStyle(.green)

                    Button {
                        exportPackageZip()
                    } label: {
                        Label("Xuất gói đề thi (TNMaker.zip)", systemImage: "shippingbox.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MMixTheme.pink)
                    .disabled(isLoading)
                    .controlSize(.large)

                    if let lastExport = lastExportURL {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text("Đã xuất:")
                                    .font(.caption.weight(.semibold))
                            }
                            Text(lastExport.lastPathComponent)
                                .font(.caption.bold())
                                .lineLimit(1)
                            HStack(spacing: 8) {
                                Button("Mở thư mục", systemImage: "folder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([lastExport])
                                }
                                .buttonStyle(.borderless)
                                .font(.caption)

                                Button("Mở file", systemImage: "arrow.up.forward.app") {
                                    NSWorkspace.shared.open(lastExport)
                                }
                                .buttonStyle(.borderless)
                                .font(.caption)
                            }
                        }
                        .padding(8)
                        .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.green.opacity(0.3), lineWidth: 1))
                    }
                }
            }
            .padding(18)
        }
        .background(Color.white)
    }

    private var header: some View {
        VStack(spacing: 8) {
            Text("DTMix – Trộn đề trắc nghiệm")
                .font(.system(size: 30, weight: .bold))
            Text("Nạp đề Word, tạo nhiều mã đề và xuất kết quả nhanh chóng")
                .font(.body)
            Label("Hoạt động ngoại tuyến · Không cần Internet", systemImage: "wifi.slash")
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(.white.opacity(0.18), in: Capsule())
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
        .padding(.horizontal, 22)
        .background(MMixTheme.gradient, in: RoundedRectangle(cornerRadius: 20))
        .overlay(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 20)
                .stroke(.white.opacity(0.24), lineWidth: 1)
        }
    }

    private var modeTabs: some View {
        HStack(spacing: 0) {
            Label("Trộn đề", systemImage: "shuffle")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(.white)
                .background(MMixTheme.gradient, in: RoundedRectangle(cornerRadius: 13))
            Label("Hướng dẫn", systemImage: "questionmark.circle")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(MMixTheme.ink)
                .contentShape(Rectangle())
                .onTapGesture { showingHelp = true }
        }
        .padding(5)
        .background(.white, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(MMixTheme.coral.opacity(0.12), lineWidth: 1))
        .shadow(color: MMixTheme.coral.opacity(0.08), radius: 12, y: 5)
    }

    private var uploadCard: some View {
        VStack(spacing: 18) {
            Text("Đề gốc")
                .font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { chooseWordFile() } label: {
                VStack(spacing: 12) {
                    Image(systemName: sourceURL == nil ? "doc.badge.plus" : "doc.text.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(MMixTheme.coral)
                    Text(sourceName)
                        .font(.headline)
                    Text(message)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 170)
                .padding(20)
                .background(isTargeted ? MMixTheme.coral.opacity(0.12) : MMixTheme.softCoral)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(MMixTheme.gradient, style: StrokeStyle(lineWidth: 2, dash: [8])))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(isLoading)
            .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isTargeted) { providers in
                handleDrop(providers: providers)
            }
            HStack {
                Button("Chọn tệp", systemImage: "folder") { chooseWordFile() }
                    .buttonStyle(.borderedProminent)
                    .disabled(isLoading)
                if sourceURL != nil {
                    Button("Đọc lại", systemImage: "arrow.clockwise") {
                        if let reloadTarget = originalSourceURL ?? sourceURL { loadAsync(url: reloadTarget) }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoading)
                }
            }
        }
        .padding(24)
        .background(.white, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(MMixTheme.coral.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 12, y: 5)
    }

    private var codeStartInput: some View {
        HStack(spacing: 8) {
            Text("Mã bắt đầu:")
            TextField("1201", value: $codeStart, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 88)
                .help("Nhập trực tiếp mã đề bắt đầu, ví dụ 1001")
        }
        .onChange(of: codeStart) { _, newValue in
            codeStart = min(9999, max(1, newValue))
        }
    }

    private var codeCountInput: some View {
        HStack(spacing: 8) {
            Text("Số lượng mã:")
            TextField("4", value: $codeCount, format: .number.grouping(.never))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 60)
                .help("Nhập trực tiếp số lượng mã đề cần tạo")
            Stepper("", value: $codeCount, in: 1...99)
                .labelsHidden()
        }
        .onChange(of: codeCount) { _, newValue in
            codeCount = min(99, max(1, newValue))
        }
    }

    private var guideCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Quy trình DTMix", systemImage: "arrow.right.circle")
                .font(.title2.weight(.semibold))
            Text("1. Chọn đề Word  →  2. Kiểm tra số câu  →  3. Chọn số mã  →  4. Xuất đề và đáp án")
                .foregroundStyle(.secondary)
            Text("Bản đầu hỗ trợ đề .docx. File .doc cũ cần lưu lại thành .docx trước khi nạp.")
                .font(.callout)
                .foregroundStyle(.orange)
            HStack {
                Spacer()
                Text("Created by Van Loi Nguyen")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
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

        let response = panel.runModal()
        if response == .OK, let selectedURL = panel.url {
            loadAsync(url: selectedURL)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            DispatchQueue.main.async { loadAsync(url: url) }
        }
        return true
    }

    private func loadAsync(url: URL) {
        guard url.pathExtension.lowercased() == "docx" else {
            errorMessage = "DTMix hiện đọc file .docx. Thầy hãy mở file .doc bằng Word rồi chọn Save As → Word Document (.docx)."
            return
        }
        loadTask?.cancel()
        loadGeneration += 1
        let expectedGen = loadGeneration
        isLoading = true
        message = "Đang nạp file \(url.lastPathComponent)..."

        loadTask = Task.detached(priority: .userInitiated) {
            do {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let localSourceURL = try Self.makeLocalWorkingCopy(of: url)
                try Task.checkCancellation()
                let result = try WordImportService.parse(url: localSourceURL)
                try Task.checkCancellation()

                await MainActor.run {
                    guard expectedGen == self.loadGeneration else {
                        try? FileManager.default.removeItem(at: localSourceURL.deletingLastPathComponent())
                        return
                    }
                    MMixAppState.shared.cleanupWorkingDirectory()
                    MMixAppState.shared.activeWorkingDirectory = localSourceURL.deletingLastPathComponent()
                    self.sourceURL = localSourceURL
                    self.originalSourceURL = url
                    self.sourceName = url.lastPathComponent
                    self.drafts = result.drafts
                    let part3Drafts = result.drafts.filter { $0.part == "Phần III" }
                    let isPart3Essay = !part3Drafts.isEmpty && part3Drafts.allSatisfy { $0.type == .essay }
                    self.part3Rule = isPart3Essay ? 0 : 3
                    if !result.info.school.isEmpty { self.schoolName = result.info.school }
                    if !result.info.group.isEmpty { self.groupName = result.info.group }
                    if !result.info.title.isEmpty { self.examTitle = result.info.title }
                    if !result.info.subject.isEmpty { self.subjectName = result.info.subject }
                    if !result.info.grade.isEmpty { self.gradeName = result.info.grade }
                    if !result.info.academicYear.isEmpty { self.academicYear = result.info.academicYear }
                    if !result.info.durationMinutes.isEmpty { self.durationText = result.info.durationMinutes }
                    self.variants = []
                    self.message = result.drafts.isEmpty ? "Không nhận diện được câu hỏi." : "Đã đọc xong. Thầy kiểm tra thống kê bên dưới."
                    self.isLoading = false
                }
            } catch is CancellationError {
                // Superseded by a newer file load
            } catch {
                await MainActor.run {
                    guard expectedGen == self.loadGeneration else { return }
                    self.errorAlertTitle = "Không thể đọc file"
                    self.errorMessage = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
    }

    nonisolated private static func makeLocalWorkingCopy(of source: URL) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MMixSource-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(source.lastPathComponent)

        var coordinatorError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: source, options: .withoutChanges, error: &coordinatorError) { coordinatedURL in
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try? FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(at: coordinatedURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let copyError { throw copyError }
        if let coordinatorError { throw coordinatorError }
        return destination
    }

    private func createVariants() {
        variants = MixingEngine.makeVariants(
            from: drafts,
            startCode: codeStart,
            count: codeCount,
            keepPartOrder: keepPartOrder,
            rules: ["Phần I": part1Rule, "Phần II": part2Rule, "Phần III": part3Rule, "Phần IV": part4Rule]
        )
    }

    private func updateVariantsIfGenerated() {
        if !variants.isEmpty {
            createVariants()
        }
    }

    private func syncVariantEdits(from oldDraft: ImportedQuestionDraft, to updated: ImportedQuestionDraft) {
        guard !variants.isEmpty else { return }
        let structureChanged = oldDraft.type != updated.type ||
            oldDraft.part != updated.part ||
            oldDraft.number != updated.number ||
            oldDraft.options.count != updated.options.count ||
            oldDraft.assertions.count != updated.assertions.count
        if structureChanged {
            createVariants()
            return
        }

        let optionLabels = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L"]
        let assertionLabels = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l"]

        for vIdx in variants.indices {
            for qIdx in variants[vIdx].questions.indices {
                guard variantMatchesDraft(variants[vIdx].questions[qIdx], draft: updated) else { continue }
                variants[vIdx].questions[qIdx].stem = updated.stem
                variants[vIdx].questions[qIdx].hasContentEdits = updated.hasContentEdits
                variants[vIdx].questions[qIdx].hasStemEdits = updated.hasStemEdits
                if updated.type == .multipleChoice {
                    let reordered = variants[vIdx].questions[qIdx].sourceOptionIndices.compactMap {
                        updated.options.indices.contains($0) ? updated.options[$0] : nil
                    }
                    if reordered.count == updated.options.count {
                        variants[vIdx].questions[qIdx].options = MixingEngine.relabel(reordered, labels: optionLabels, separator: ". ")
                    }
                } else if updated.type == .trueFalse {
                    let reordered = variants[vIdx].questions[qIdx].sourceAssertionIndices.compactMap {
                        updated.assertions.indices.contains($0) ? updated.assertions[$0] : nil
                    }
                    if reordered.count == updated.assertions.count {
                        variants[vIdx].questions[qIdx].assertions = MixingEngine.relabel(reordered, labels: assertionLabels, separator: ") ")
                    }
                }
            }
        }
        syncVariantAnswer(for: updated)
    }

    private func variantMatchesDraft(_ q: MixedQuestion, draft: ImportedQuestionDraft) -> Bool {
        if let draftID = q.sourceDraftID {
            return draftID == draft.id
        }
        let matchesByOrder = draft.sourceOrderInPart >= 0 && q.sourcePart == draft.sourcePart && q.sourceOrderInPart == draft.sourceOrderInPart && q.sourceNumber == draft.number
        let matchesByNumber = draft.sourceOrderInPart < 0 && q.part == draft.part && q.sourceNumber == draft.number
        return matchesByOrder || matchesByNumber
    }

    private func syncVariantAnswer(for draft: ImportedQuestionDraft) {
        guard !variants.isEmpty else { return }
        let optionLabels = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L"]
        let assertionLabels = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l"]

        for vIdx in variants.indices {
            for qIdx in variants[vIdx].questions.indices {
                let q = variants[vIdx].questions[qIdx]
                guard variantMatchesDraft(q, draft: draft) else { continue }

                switch draft.type {
                case .multipleChoice:
                    let origAns = draft.answerText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    let origIdx = draft.options.indices.first(where: {
                        MixingEngine.optionLabel(in: draft.options[$0]) == origAns
                    }) ?? optionLabels.firstIndex(of: origAns).flatMap { draft.options.indices.contains($0) ? $0 : nil }
                    if let origIdx, let newIdx = q.sourceOptionIndices.firstIndex(of: origIdx), optionLabels.indices.contains(newIdx) {
                        variants[vIdx].questions[qIdx].answerText = optionLabels[newIdx]
                    } else {
                        variants[vIdx].questions[qIdx].answerText = origAns
                    }
                case .trueFalse:
                    let origSet = Set(draft.answerText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
                    var origCorrectIndices = Set<Int>()
                    for (idx, assertion) in draft.assertions.enumerated() {
                        let lbl = MixingEngine.assertionLabel(in: assertion) ?? (assertionLabels.indices.contains(idx) ? assertionLabels[idx] : "")
                        if origSet.contains(lbl) {
                            origCorrectIndices.insert(idx)
                        }
                    }
                    variants[vIdx].questions[qIdx].answerText = q.sourceAssertionIndices.enumerated().compactMap { newIdx, origIdx in
                        guard origCorrectIndices.contains(origIdx), assertionLabels.indices.contains(newIdx) else { return nil }
                        return assertionLabels[newIdx]
                    }.joined(separator: ", ")
                case .shortAnswer, .essay:
                    variants[vIdx].questions[qIdx].answerText = draft.answerText
                }
            }
        }
    }

    private var exportInfo: ExamExportInfo {
        ExamExportInfo(
            title: examTitle,
            school: schoolName,
            group: groupName,
            subject: subjectName,
            grade: gradeName,
            academicYear: academicYear,
            durationMinutes: durationText,
            pageFitMode: fitFourA4Pages ? .fit4A4Pages : .preserveTemplate
        )
    }

    private func exportPackageZip() {
        guard !isLoading else { return }
        guard let destinationURL = MixerExportService.choosePackageDestination(asZip: true) else { return }

        let snapshotVariants = variants
        let snapshotSourceName = sourceName
        let snapshotSourceURL = sourceURL
        let snapshotInfo = exportInfo

        isLoading = true
        message = "Đang xuất gói đề thi (\(snapshotVariants.count) mã đề)..."

        Task.detached(priority: .userInitiated) {
            do {
                let result = try MixerExportService.exportPackageWithReport(
                    variants: snapshotVariants,
                    sourceName: snapshotSourceName,
                    sourceURL: snapshotSourceURL,
                    info: snapshotInfo,
                    asZip: true,
                    to: destinationURL
                )
                let url = result.url
                let summary = result.summary
                await MainActor.run {
                    self.isLoading = false
                    self.lastExportURL = url
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    let exceeding = summary.exceedingFourPagesCodes
                    let fontSummary = summary.layoutMode == .fit4A4Pages
                        ? " Bố cục A4 dọc, cỡ chữ thống nhất \(summary.chosenFontSizePt) pt."
                        : ""
                    let overflowSummary = exceeding.isEmpty
                        ? ""
                        : " Cảnh báo: mã đề \(exceeding.map(String.init).joined(separator: ", ")) ước tính vẫn vượt quá 4 trang A4 dù đã thu gọn tối đa an toàn."
                    self.exportResult = ExportResultInfo(
                        title: "Xuất gói đề thi thành công!",
                        fileURL: url,
                        isZip: true,
                        isFolder: false,
                        variantCount: snapshotVariants.count,
                        message: "Đã tạo file nén \(url.lastPathComponent) chứa \(snapshotVariants.count) mã đề Word riêng lẻ, 1 file đề gộp tất cả các mã đề, bảng đáp án Excel và mã QR TNMaker.\(fontSummary)",
                        layoutSummary: summary
                    )
                    self.message = "Đã xuất gói đề thi: \(url.lastPathComponent)\(fontSummary)\(overflowSummary)"
                }
            } catch {
                await MainActor.run {
                    self.isLoading = false
                    self.errorAlertTitle = "Không thể xuất gói đề thi"
                    self.errorMessage = error.localizedDescription
                    self.message = "Xuất gói đề thi thất bại."
                }
            }
        }
    }
}

private struct MixRulePicker: View {
    let title: String
    @Binding var value: Int

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Picker("", selection: $value) {
                Text("0 – Không trộn").tag(0)
                Text("1 – Trộn câu").tag(1)
                Text("2 – Trộn đáp án").tag(2)
                Text("3 – Trộn cả hai").tag(3)
            }
            .labelsHidden()
            .frame(width: 190)
        }
    }
}

private struct HelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Text("Cách chuẩn bị đề trộn").font(.title.bold())
                Spacer()
                Button("Đóng") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.borderedProminent)
                    .tint(MMixTheme.coral)
            }
            Text("• DTMix chạy hoàn toàn trên máy, không cần Internet.\n• Mỗi câu bắt đầu bằng “Câu 1.”, “Câu 2.”…; đề tiếng Anh có thể dùng “Question 1.”.\n• Phần I dùng A., B., C., D.\n• Phần II dùng a), b), c), d); đáp án đúng nên được gạch chân.\n• Phần III dùng chữ in hoa + dấu chấm, ví dụ “A. 22,4”; không thêm đơn vị hay sai số.\n• Có thể đặt thẻ <g0>, <g1>, <g2>, <g3> để quy định cách trộn; thêm # để giữ nguyên vị trí phần.\n• Đáp án có thể ghi sau câu dưới dạng “Đáp án: A” hoặc “ĐA: A”.")
            Spacer()
            HStack {
                Spacer()
                Text("Created by Van Loi Nguyen")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(28)
    }
}

private struct ExamPreviewPane: View {
    @Binding var drafts: [ImportedQuestionDraft]
    let sourceURL: URL?
    let originalSourceURL: URL?
    var onDraftsChanged: (() -> Void)? = nil
    var onDraftEdited: ((ImportedQuestionDraft, ImportedQuestionDraft) -> Void)? = nil
    var onDraftAnswerUpdated: ((ImportedQuestionDraft) -> Void)? = nil

    @State private var editingDraft: ImportedQuestionDraft?
    @State private var showQuickLook = false

    private var groups: [(String, [ImportedQuestionDraft])] {
        var result: [(String, [ImportedQuestionDraft])] = []
        for draft in drafts {
            if let index = result.firstIndex(where: { $0.0 == draft.part }) {
                result[index].1.append(draft)
            } else {
                result.append((draft.part, [draft]))
            }
        }
        return result
    }

    private var draftsSummary: String {
        var items: [String] = []
        let p1 = drafts.filter { $0.part == "Phần I" }.count
        let p2 = drafts.filter { $0.part == "Phần II" }.count
        let p3 = drafts.filter { $0.part == "Phần III" }.count
        let p4 = drafts.filter { $0.part == "Phần IV" }.count
        if p1 > 0 { items.append("Phần I: \(p1)") }
        if p2 > 0 { items.append("Phần II: \(p2)") }
        if p3 > 0 { items.append("Phần III: \(p3)") }
        if p4 > 0 { items.append("Phần IV: \(p4)") }
        return items.isEmpty ? "" : items.joined(separator: " • ")
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Xem lại và chỉnh sửa đề").font(.title2.bold())
                        Text("\(drafts.count) câu được nhận diện • \(draftsSummary)")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if let sourceURL {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("Trang gốc — công thức và hình minh họa", systemImage: "doc.richtext")
                                .font(.headline)
                            Spacer()
                            Button {
                                showQuickLook.toggle()
                            } label: {
                                Label(showQuickLook ? "Thu gọn bản xem Word" : "Xem nhanh trang gốc", systemImage: showQuickLook ? "chevron.up" : "chevron.down")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                NSWorkspace.shared.open(originalSourceURL ?? sourceURL)
                            } label: {
                                Label("Mở bằng Word", systemImage: "arrow.up.forward.app")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Mở file Word gốc bằng ứng dụng mặc định trên máy")
                        }
                        if showQuickLook {
                            Text("Bản xem này giữ nguyên bố cục, công thức và hình trong Word.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            WordDocumentQuickLookView(url: sourceURL)
                                .frame(height: 430)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 10))
                }

                ForEach(groups, id: \.0) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(group.0)
                            .font(.headline)
                            .padding(.top, 8)
                        ForEach(group.1) { draft in
                            DraftQuestionCard(
                                draft: draft,
                                onEdit: {
                                    editingDraft = draft
                                },
                                onSelectAnswer: { answer in
                                    updateDraftAnswer(id: draft.id, answer: answer)
                                },
                                onToggleAssertion: { label in
                                    toggleAssertion(id: draft.id, label: label)
                                },
                                onUpdateShortAnswer: { text in
                                    updateDraftAnswer(id: draft.id, answer: text)
                                },
                                onSplitQuestion: draft.hasMultipleQuestions ? {
                                    splitQuestion(id: draft.id)
                                } : nil
                            )
                        }
                    }
                }
            }
            .padding(22)
        }
        .background(MMixTheme.canvas)
        .sheet(item: $editingDraft) { draftToEdit in
            ImportedDraftEditorView(
                draft: draftToEdit,
                onSave: { updated in
                    if let idx = drafts.firstIndex(where: { $0.id == updated.id }) {
                        let oldDraft = drafts[idx]
                        drafts[idx] = updated
                        if updated.hasContentEdits {
                            if let onDraftEdited {
                                onDraftEdited(oldDraft, updated)
                            } else {
                                onDraftsChanged?()
                            }
                        } else {
                            onDraftAnswerUpdated?(updated)
                        }
                    }
                },
                onSplit: { q1, q2 in
                    if let idx = drafts.firstIndex(where: { $0.id == q1.id }) {
                        drafts[idx] = q1
                        drafts.insert(q2, at: idx + 1)
                        renumberDrafts(inPart: q1.part)
                        onDraftsChanged?()
                    }
                }
            )
        }
    }

    private func updateDraftAnswer(id: UUID, answer: String) {
        if let idx = drafts.firstIndex(where: { $0.id == id }) {
            drafts[idx].answerText = answer
            onDraftAnswerUpdated?(drafts[idx])
        }
    }

    private func toggleAssertion(id: UUID, label: String) {
        if let idx = drafts.firstIndex(where: { $0.id == id }) {
            var set = Set(drafts[idx].answerText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
            if set.contains(label.lowercased()) {
                set.remove(label.lowercased())
            } else {
                set.insert(label.lowercased())
            }
            drafts[idx].answerText = set.sorted().joined(separator: ", ")
            onDraftAnswerUpdated?(drafts[idx])
        }
    }

    private func splitQuestion(id: UUID) {
        if let idx = drafts.firstIndex(where: { $0.id == id }),
           let (q1, q2) = drafts[idx].splitIfMultiple() {
            drafts[idx] = q1
            drafts.insert(q2, at: idx + 1)
            renumberDrafts(inPart: q1.part)
            onDraftsChanged?()
        }
    }

    private func renumberDrafts(inPart part: String) {
        var next = 1
        for i in drafts.indices where drafts[i].part == part {
            drafts[i].number = next
            next += 1
        }
    }
}

private struct DraftQuestionCard: View {
    let draft: ImportedQuestionDraft
    let onEdit: () -> Void
    let onSelectAnswer: (String) -> Void
    let onToggleAssertion: (String) -> Void
    let onUpdateShortAnswer: (String) -> Void
    var onSplitQuestion: (() -> Void)? = nil

    @State private var shortAnswerText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header bar
            HStack {
                Text("Câu \(draft.number)")
                    .font(.headline)
                    .foregroundStyle(MMixTheme.coral)

                Text(typeBadge)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.12), in: Capsule())

                Spacer()

                if let onSplitQuestion {
                    Button(action: onSplitQuestion) {
                        Label("Tách câu", systemImage: "scissors")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                    .help("Tách câu bị dính này thành 2 câu riêng biệt")
                }

                Button(action: onEdit) {
                    Label("Sửa", systemImage: "pencil")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(MMixTheme.coral)
                .help("Chỉnh sửa nội dung câu hỏi, phương án và đáp án")
            }

            // Question Stem
            Text(draft.stem)
                .font(.body.weight(.medium))
                .textSelection(.enabled)

            // Multiple Choice Options
            if draft.type == .multipleChoice {
                // Quick answer selector pills: [ A ] [ B ] [ C ] [ D ]
                HStack(spacing: 6) {
                    Text("Đáp án đúng:")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    ForEach(["A", "B", "C", "D"], id: \.self) { label in
                        let isSelected = draft.answerText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == label
                        Button(action: { onSelectAnswer(label) }) {
                            Text(label)
                                .font(.caption.bold())
                                .frame(minWidth: 26, minHeight: 22)
                                .background(isSelected ? Color.red : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                                .foregroundStyle(isSelected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                        .help("Bấm để chọn đáp án \(label)")
                    }
                }
                .padding(.vertical, 2)

                // Option list (clickable rows)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(draft.options.enumerated()), id: \.offset) { index, option in
                        let label = optionLetter(for: option, index: index)
                        let isSelected = !draft.answerText.isEmpty && draft.answerText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == label
                        Button(action: { onSelectAnswer(label) }) {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? .red : .secondary)
                                    .font(.subheadline)
                                Text(option)
                                    .foregroundStyle(isSelected ? .red : .primary)
                                    .fontWeight(isSelected ? .semibold : .regular)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if draft.type == .trueFalse {
                // True/False assertions with toggle buttons
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(draft.assertions.enumerated()), id: \.offset) { index, assertion in
                        let label = ["a", "b", "c", "d"].indices.contains(index) ? ["a", "b", "c", "d"][index] : String(index + 1)
                        let isTrue = isAssertionMarked(label: label)
                        HStack(alignment: .top, spacing: 8) {
                            Button(action: { onToggleAssertion(label) }) {
                                Text(isTrue ? "Đúng" : "Sai")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(isTrue ? Color.red : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                                    .foregroundStyle(isTrue ? .white : .secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Bấm để đổi Đúng/Sai cho mệnh đề \(label)")

                            Text(assertion)
                                .foregroundStyle(isTrue ? .red : .primary)
                                .fontWeight(isTrue ? .semibold : .regular)
                            Spacer()
                        }
                    }
                }
            } else if draft.type == .shortAnswer {
                // Short Answer
                HStack(spacing: 8) {
                    Text("Đáp án:")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.red)
                    TextField("Nhập đáp án (VD: 44, 0,13...)", text: $shortAnswerText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 220)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.red)
                        .onSubmit {
                            onUpdateShortAnswer(shortAnswerText)
                        }
                    if shortAnswerText != draft.answerText {
                        Button("Lưu đáp án") {
                            onUpdateShortAnswer(shortAnswerText)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .font(.caption)
                    }
                }
                .onAppear { shortAnswerText = draft.answerText }
                .onChange(of: draft.answerText) { _, newVal in
                    if shortAnswerText != newVal { shortAnswerText = newVal }
                }
                .onChange(of: shortAnswerText) { _, newVal in
                    if newVal != draft.answerText {
                        onUpdateShortAnswer(newVal)
                    }
                }
            } else if draft.type == .essay {
                // Essay (Tự luận): Stem already contains the problem description and sub-questions.
                EmptyView()
            }

            if !draft.mediaFileNames.isEmpty {
                Label("\(draft.mediaFileNames.count) hình minh họa — xem ở trang gốc phía trên", systemImage: "photo")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let warning = draft.warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(MMixTheme.coral.opacity(0.14)))
    }

    private var typeBadge: String {
        switch draft.type {
        case .multipleChoice: return "Trắc nghiệm"
        case .trueFalse: return "Đúng / Sai"
        case .shortAnswer: return "Trả lời ngắn"
        case .essay: return "Tự luận"
        }
    }

    private func optionLetter(for option: String, index: Int) -> String {
        if let label = MixingEngine.optionLabel(in: option), ["A", "B", "C", "D"].contains(label) {
            return label
        }
        let labels = ["A", "B", "C", "D"]
        return labels.indices.contains(index) ? labels[index] : "A"
    }

    private func isAssertionMarked(label: String) -> Bool {
        let set = Set(draft.answerText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        return set.contains(label.lowercased())
    }
}

struct ExportResultInfo: Identifiable {
    let id = UUID()
    let title: String
    let fileURL: URL
    let isZip: Bool
    let isFolder: Bool
    let variantCount: Int
    let message: String
    var layoutSummary: DocxExportLayoutSummary? = nil
}

struct ExportSuccessModal: View {
    let info: ExportResultInfo
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(.green)

            VStack(spacing: 6) {
                Text(info.title)
                    .font(.title2.weight(.bold))
                Text(info.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if let summary = info.layoutSummary, !summary.exceedingFourPagesCodes.isEmpty {
                let codeList = summary.exceedingFourPagesCodes.map(String.init).joined(separator: ", ")
                Label(
                    "Mã đề vượt 4 trang A4 (giữ nguyên toàn bộ nội dung ở cỡ chữ \(summary.chosenFontSizePt) pt): \(codeList)",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: info.isFolder ? "folder.fill" : (info.isZip ? "archivebox.fill" : "doc.fill"))
                        .font(.title2)
                        .foregroundStyle(MMixTheme.pink)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(info.fileURL.lastPathComponent)
                            .font(.headline)
                        Text(info.fileURL.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }

                if info.isZip || info.isFolder {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Các tệp có trong gói xuất:")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Label("\(info.variantCount) file đề Word riêng lẻ (Mã đề ...docx)", systemImage: "doc.text.fill")
                            .font(.caption)
                            .foregroundStyle(.primary)
                        Label("1 file đề gộp tất cả các mã đề (Đề gộp tất cả các mã đề.docx)", systemImage: "doc.on.doc.fill")
                            .font(.caption)
                            .foregroundStyle(.primary)
                        Label("1 file bảng đáp án Excel (Đáp án.xlsx)", systemImage: "tablecells.fill")
                            .font(.caption)
                            .foregroundStyle(.primary)
                        Label(
                            info.variantCount > 24
                                ? "Mã QR chấm thi TNMaker (QRCode_TNMaker_1.png, ...)"
                                : "Mã QR chấm thi TNMaker (QRCode_TNMaker.png)",
                            systemImage: "qrcode"
                        )
                            .font(.caption)
                            .foregroundStyle(.primary)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.18), lineWidth: 1))

            HStack(spacing: 12) {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([info.fileURL])
                } label: {
                    Label("Mở thư mục", systemImage: "folder")
                        .frame(minWidth: 110)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    NSWorkspace.shared.open(info.fileURL)
                } label: {
                    Label(info.isFolder ? "Vào thư mục" : "Mở file", systemImage: info.isFolder ? "folder.badge.gearshape" : "arrow.up.forward.app")
                        .frame(minWidth: 110)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("Đóng") {
                    onDismiss()
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
                .foregroundStyle(.secondary)
            }
        }
        .padding(26)
        .frame(width: 500)
    }
}
