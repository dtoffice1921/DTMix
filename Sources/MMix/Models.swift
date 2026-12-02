import Foundation
import SwiftData

enum QuestionType: String, Codable, CaseIterable, Hashable, Sendable {
    case multipleChoice
    case trueFalse
    case shortAnswer
    case essay

    var title: String {
        switch self {
        case .multipleChoice: "Một đáp án"
        case .trueFalse: "Đúng / Sai"
        case .shortAnswer: "Trả lời ngắn"
        case .essay: "Tự luận"
        }
    }
}

enum ExamPart: String, Codable, CaseIterable, Hashable {
    case part1 = "Phần I"
    case part2 = "Phần II"
    case part3 = "Phần III"
    case part4 = "Phần IV"
}

enum QuestionDifficulty: String, Codable, CaseIterable, Hashable {
    case nhậnBiết = "Nhận biết"
    case thôngHiểu = "Thông hiểu"
    case vậnDụng = "Vận dụng"
}

enum QuestionStatus: String, Codable, CaseIterable, Hashable {
    case draft = "Nháp"
    case approved = "Đã duyệt"
    case retired = "Ngừng dùng"
}

enum AnswerStatus: String, Codable, CaseIterable, Hashable {
    case missing = "Thiếu đáp án"
    case complete = "Đủ đáp án"
    case conflict = "Cần kiểm tra"
}

@Model
final class CurriculumNode {
    @Attribute(.unique) var id: UUID
    var grade: Int
    var title: String
    var parentTitle: String?
    var isArchived: Bool

    init(grade: Int, title: String, parentTitle: String? = nil) {
        self.id = UUID()
        self.grade = grade
        self.title = title
        self.parentTitle = parentTitle
        self.isArchived = false
    }
}

@Model
final class SourceDocument {
    @Attribute(.unique) var id: UUID
    var fileName: String
    var filePath: String?
    var importedAt: Date
    var checksum: String?

    init(fileName: String, filePath: String? = nil) {
        self.id = UUID()
        self.fileName = fileName
        self.filePath = filePath
        self.importedAt = .now
        self.checksum = nil
    }
}

@Model
final class Question {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var code: String
    var grade: Int
    var typeRawValue: String
    var difficultyRawValue: String
    var statusRawValue: String
    var answerStatusRawValue: String
    var stem: String
    var explanation: String
    var tags: [String]
    var createdAt: Date
    var updatedAt: Date
    var usageCount: Int
    var lastUsedAt: Date?

    var type: QuestionType {
        get { QuestionType(rawValue: typeRawValue) ?? .multipleChoice }
        set { typeRawValue = newValue.rawValue }
    }

    var difficulty: QuestionDifficulty {
        get { QuestionDifficulty(rawValue: difficultyRawValue) ?? .nhậnBiết }
        set { difficultyRawValue = newValue.rawValue }
    }

    var status: QuestionStatus {
        get { QuestionStatus(rawValue: statusRawValue) ?? .draft }
        set { statusRawValue = newValue.rawValue }
    }

    var answerStatus: AnswerStatus {
        get { AnswerStatus(rawValue: answerStatusRawValue) ?? .missing }
        set { answerStatusRawValue = newValue.rawValue }
    }

    @Relationship(deleteRule: .cascade, inverse: \QuestionOption.question)
    var options: [QuestionOption] = []

    @Relationship(deleteRule: .cascade, inverse: \QuestionAssertion.question)
    var assertions: [QuestionAssertion] = []

    @Relationship(deleteRule: .cascade, inverse: \ShortAnswer.question)
    var shortAnswer: ShortAnswer?

    @Relationship(deleteRule: .cascade, inverse: \MediaAsset.question)
    var mediaAssets: [MediaAsset] = []

    var source: SourceDocument?
    var curriculum: CurriculumNode?

    init(code: String, grade: Int, type: QuestionType, stem: String) {
        self.id = UUID()
        self.code = code
        self.grade = grade
        self.typeRawValue = type.rawValue
        self.difficultyRawValue = QuestionDifficulty.nhậnBiết.rawValue
        self.statusRawValue = QuestionStatus.draft.rawValue
        self.answerStatusRawValue = AnswerStatus.missing.rawValue
        self.stem = stem
        self.explanation = ""
        self.tags = []
        self.createdAt = .now
        self.updatedAt = .now
        self.usageCount = 0
    }
}

@Model
final class QuestionOption {
    @Attribute(.unique) var id: UUID
    var label: String
    var content: String
    var orderIndex: Int
    var isCorrect: Bool
    var question: Question?

    init(label: String, content: String, orderIndex: Int, isCorrect: Bool = false) {
        self.id = UUID()
        self.label = label
        self.content = content
        self.orderIndex = orderIndex
        self.isCorrect = isCorrect
    }
}

@Model
final class QuestionAssertion {
    @Attribute(.unique) var id: UUID
    var label: String
    var content: String
    var orderIndex: Int
    var isCorrect: Bool
    var question: Question?

    init(label: String, content: String, orderIndex: Int, isCorrect: Bool = false) {
        self.id = UUID()
        self.label = label
        self.content = content
        self.orderIndex = orderIndex
        self.isCorrect = isCorrect
    }
}

@Model
final class ShortAnswer {
    @Attribute(.unique) var id: UUID
    var answerText: String
    var question: Question?

    init(answerText: String) {
        self.id = UUID()
        self.answerText = answerText
    }
}

@Model
final class MediaAsset {
    @Attribute(.unique) var id: UUID
    var relativePath: String
    var mediaType: String
    var altText: String
    var orderIndex: Int
    var question: Question?

    init(relativePath: String, mediaType: String, altText: String = "", orderIndex: Int = 0) {
        self.id = UUID()
        self.relativePath = relativePath
        self.mediaType = mediaType
        self.altText = altText
        self.orderIndex = orderIndex
    }
}

@Model
final class Exam {
    @Attribute(.unique) var id: UUID
    var title: String
    var grade: Int
    var durationMinutes: Int
    var academicYear: String
    var statusRawValue: String
    var totalPoints: Double
    var createdAt: Date
    var finalizedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \MatrixCell.exam)
    var matrixCells: [MatrixCell] = []

    @Relationship(deleteRule: .cascade, inverse: \ExamQuestion.exam)
    var examQuestions: [ExamQuestion] = []

    init(title: String, grade: Int, durationMinutes: Int, academicYear: String) {
        self.id = UUID()
        self.title = title
        self.grade = grade
        self.durationMinutes = durationMinutes
        self.academicYear = academicYear
        self.statusRawValue = "Nháp"
        self.totalPoints = 10
        self.createdAt = .now
    }
}

@Model
final class MatrixCell {
    @Attribute(.unique) var id: UUID
    var topic: String
    var difficultyRawValue: String
    var questionTypeRawValue: String
    var partRawValue: String
    var requiredCount: Int
    var pointsPerQuestion: Double
    var exam: Exam?

    init(topic: String, difficulty: QuestionDifficulty, questionType: QuestionType, requiredCount: Int, part: ExamPart = .part1, pointsPerQuestion: Double = 1) {
        self.id = UUID()
        self.topic = topic
        self.difficultyRawValue = difficulty.rawValue
        self.questionTypeRawValue = questionType.rawValue
        self.partRawValue = part.rawValue
        self.requiredCount = requiredCount
        self.pointsPerQuestion = pointsPerQuestion
    }
}

@Model
final class ExamQuestion {
    @Attribute(.unique) var id: UUID
    var position: Int
    var points: Double
    var isLocked: Bool
    var snapshotJSON: String
    var sourceRevision: Int
    var partRawValue: String
    var question: Question?
    var exam: Exam?

    init(position: Int, points: Double, question: Question? = nil, part: ExamPart = .part1) {
        self.id = UUID()
        self.position = position
        self.points = points
        self.isLocked = false
        self.snapshotJSON = "{}"
        self.sourceRevision = 1
        self.partRawValue = part.rawValue
        self.question = question
    }
}
