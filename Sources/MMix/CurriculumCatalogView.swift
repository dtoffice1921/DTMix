import SwiftUI
import SwiftData

struct CurriculumPicker: View {
    @Query(sort: \CurriculumNode.title) private var nodes: [CurriculumNode]
    @Binding var grade: Int
    @Binding var topic: String

    private var availableNodes: [CurriculumNode] {
        nodes.filter { $0.grade == grade && !$0.isArchived }
    }

    var body: some View {
        Picker("Chủ đề chính", selection: $topic) {
            Text("Chưa chọn").tag("")
            ForEach(availableNodes) { node in
                Text(node.title).tag(node.title)
            }
        }
        .onChange(of: grade) { _, newGrade in
            if !nodes.contains(where: { $0.grade == newGrade && $0.title == topic && !$0.isArchived }) {
                topic = ""
            }
        }
    }
}

struct CurriculumCatalogView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\CurriculumNode.grade), SortDescriptor(\CurriculumNode.title)]) private var nodes: [CurriculumNode]

    @State private var selectedGrade = 12
    @State private var newTopic = ""

    private var visibleNodes: [CurriculumNode] {
        nodes.filter { $0.grade == selectedGrade }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Danh mục chủ đề")
                .font(.title2.weight(.semibold))
            Text("Danh mục này được dùng trong bộ lọc, trình soạn thảo và ma trận đề.")
                .foregroundStyle(.secondary)

            HStack {
                Picker("Khối", selection: $selectedGrade) {
                    ForEach(9...12, id: \.self) { Text("Lớp \($0)").tag($0) }
                }
                .frame(width: 150)
                TextField("Tên chủ đề mới", text: $newTopic)
                    .textFieldStyle(.roundedBorder)
                Button("Thêm", systemImage: "plus") { addTopic() }
                    .disabled(newTopic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            List(visibleNodes) { node in
                HStack {
                    Text(node.title)
                    Spacer()
                    if node.isArchived {
                        Text("Đã lưu trữ").foregroundStyle(.secondary).font(.caption)
                    } else {
                        Button("Lưu trữ") {
                            node.isArchived = true
                            try? modelContext.save()
                        }
                            .buttonStyle(.borderless)
                    }
                }
            }
            .overlay {
                if visibleNodes.isEmpty {
                    ContentUnavailableView("Chưa có chủ đề", systemImage: "list.bullet", description: Text("Thầy có thể nạp danh mục mặc định hoặc thêm chủ đề mới."))
                }
            }

            HStack {
                Button("Nạp danh mục mặc định") { seedDefaults() }
                Spacer()
                Text("Các chủ đề đã dùng trong câu hỏi không bị xóa khỏi dữ liệu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(minWidth: 650, minHeight: 480)
    }

    private func addTopic() {
        let title = newTopic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        guard !nodes.contains(where: { $0.grade == selectedGrade && $0.title.caseInsensitiveCompare(title) == .orderedSame }) else {
            newTopic = ""
            return
        }
        modelContext.insert(CurriculumNode(grade: selectedGrade, title: title))
        try? modelContext.save()
        newTopic = ""
    }

    private func seedDefaults() {
        let defaults: [Int: [String]] = [
            9: ["Năng lượng", "Điện", "Điện từ", "Ánh sáng"],
            10: ["Mô tả chuyển động", "Lực và chuyển động", "Năng lượng", "Động lượng", "Chuyển động tròn", "Biến dạng vật rắn", "Trái Đất và bầu trời"],
            11: ["Dao động", "Sóng", "Trường hấp dẫn", "Điện trường", "Dòng điện và mạch điện", "Từ trường", "Vật lí nhiệt", "Khí lí tưởng"],
            12: ["Vật lí nhiệt", "Khí lí tưởng", "Từ trường", "Vật lí hạt nhân"]
        ]
        for (grade, titles) in defaults {
            for title in titles where !nodes.contains(where: { $0.grade == grade && $0.title == title }) {
                modelContext.insert(CurriculumNode(grade: grade, title: title))
            }
        }
        try? modelContext.save()
    }
}
