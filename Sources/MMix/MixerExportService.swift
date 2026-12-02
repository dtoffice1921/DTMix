import Foundation
import AppKit
import UniformTypeIdentifiers
import CoreImage

enum DocxPageFitMode: String, Codable, CaseIterable, Sendable {
    case fit4A4Pages = "fit4A4Pages"
    case preserveTemplate = "preserveTemplate"
}

struct DocxLayoutProfile: Sendable, Equatable {
    var fontSizePt: Int
    var lineSpacing240: Int
    var stemBeforeTwips: Int
    var stemAfterTwips: Int
    var optionBeforeTwips: Int
    var optionAfterTwips: Int
    var partHeaderBeforeTwips: Int
    var partHeaderAfterTwips: Int
    var marginTopTwips: Int
    var marginBottomTwips: Int
    var marginLeftTwips: Int
    var marginRightTwips: Int
    var headerTwips: Int
    var footerTwips: Int
    var overrideMargins: Bool
    var forceUniformFontSize: Bool

    var fontHalfPoints: Int { fontSizePt * 2 }

    static let standard13pt = DocxLayoutProfile(
        fontSizePt: 13,
        lineSpacing240: 264,
        stemBeforeTwips: 60,
        stemAfterTwips: 40,
        optionBeforeTwips: 30,
        optionAfterTwips: 30,
        partHeaderBeforeTwips: 100,
        partHeaderAfterTwips: 40,
        marginTopTwips: 964,
        marginBottomTwips: 964,
        marginLeftTwips: 1020,
        marginRightTwips: 1020,
        headerTwips: 510,
        footerTwips: 510,
        overrideMargins: false,
        forceUniformFontSize: true
    )

    static let compact13pt = DocxLayoutProfile(
        fontSizePt: 13,
        lineSpacing240: 240,
        stemBeforeTwips: 20,
        stemAfterTwips: 10,
        optionBeforeTwips: 10,
        optionAfterTwips: 10,
        partHeaderBeforeTwips: 80,
        partHeaderAfterTwips: 20,
        marginTopTwips: 720,
        marginBottomTwips: 720,
        marginLeftTwips: 850,
        marginRightTwips: 850,
        headerTwips: 425,
        footerTwips: 425,
        overrideMargins: true,
        forceUniformFontSize: true
    )

    static let balanced12pt = DocxLayoutProfile(
        fontSizePt: 12,
        lineSpacing240: 252,
        stemBeforeTwips: 40,
        stemAfterTwips: 20,
        optionBeforeTwips: 20,
        optionAfterTwips: 20,
        partHeaderBeforeTwips: 80,
        partHeaderAfterTwips: 30,
        marginTopTwips: 850,
        marginBottomTwips: 850,
        marginLeftTwips: 907,
        marginRightTwips: 907,
        headerTwips: 454,
        footerTwips: 454,
        overrideMargins: true,
        forceUniformFontSize: true
    )

    static let compact12pt = DocxLayoutProfile(
        fontSizePt: 12,
        lineSpacing240: 240,
        stemBeforeTwips: 0,
        stemAfterTwips: 10,
        optionBeforeTwips: 0,
        optionAfterTwips: 10,
        partHeaderBeforeTwips: 60,
        partHeaderAfterTwips: 20,
        marginTopTwips: 680,
        marginBottomTwips: 680,
        marginLeftTwips: 794,
        marginRightTwips: 794,
        headerTwips: 397,
        footerTwips: 397,
        overrideMargins: true,
        forceUniformFontSize: true
    )

    static let preserveTemplate = DocxLayoutProfile(
        fontSizePt: 12,
        lineSpacing240: 240,
        stemBeforeTwips: 60,
        stemAfterTwips: 40,
        optionBeforeTwips: 40,
        optionAfterTwips: 40,
        partHeaderBeforeTwips: 0,
        partHeaderAfterTwips: 40,
        marginTopTwips: 1134,
        marginBottomTwips: 1134,
        marginLeftTwips: 1134,
        marginRightTwips: 1134,
        headerTwips: 709,
        footerTwips: 709,
        overrideMargins: false,
        forceUniformFontSize: false
    )

    static let a4FourPageCandidates: [DocxLayoutProfile] = [
        .standard13pt,
        .compact13pt,
        .balanced12pt,
        .compact12pt
    ]
}

struct DocxExportLayoutSummary: Sendable {
    var layoutMode: DocxPageFitMode
    var chosenFontSizePt: Int
    var variantEstimatedPages: [(code: Int, pages: Int)]
    var chosenProfile: DocxLayoutProfile = .preserveTemplate

    var exceedingFourPagesCodes: [Int] {
        variantEstimatedPages.filter { $0.pages > 4 }.map(\.code)
    }
}

struct ExamExportInfo: Sendable {
    var title: String = "ĐỀ KIỂM TRA"
    var school: String = ""
    var group: String = ""
    var subject: String = "Vật lí"
    var grade: String = ""
    var academicYear: String = "2026 – 2027"
    var durationMinutes: String = "45"
    var pageFitMode: DocxPageFitMode = .fit4A4Pages
}

enum MixerExportService {
    private static let firstTableRegex = try? NSRegularExpression(pattern: "<w:tbl\\b.*?</w:tbl>", options: [.dotMatchesLineSeparators])
    private static let runBlockRegex = try? NSRegularExpression(pattern: #"<w:r\b[^>]*>(?:(?!</w:r>).)*?</w:r>"#, options: [.dotMatchesLineSeparators])
    private static let runOpenRegex = try? NSRegularExpression(pattern: #"<w:r(?:\s[^>]*)?>"#)
    private static let dashTextOnlyRegex = try? NSRegularExpression(pattern: #"<w:t(?:\s[^<>]*)?>[\s\-–—_]{3,}</w:t>"#)
    private static let yellowHighlightRegex = try? NSRegularExpression(pattern: "<w:highlight\\b(?=[^>]*w:val=\"yellow\")[^>]*/>|<w:highlight\\b(?=[^>]*w:val=\"yellow\")[^>]*>.*?</w:highlight>", options: [.dotMatchesLineSeparators])
    private static let pageBreakTagRegex = try? NSRegularExpression(pattern: #"<w:br\b(?=[^<>]*w:type=["']page["'])[^<>]*/>"#)
    private static let rPrBlockRegex = try? NSRegularExpression(pattern: #"<w:rPr\b[^>]*>.*?</w:rPr>|<w:rPr\b[^>]*/>"#, options: [.dotMatchesLineSeparators])
    private static let rFontsTagRegex = try? NSRegularExpression(pattern: "<w:rFonts\\b[^>]*/>")
    private static let szValCheckRegex = try? NSRegularExpression(pattern: #"<w:sz\b[^>]*w:val="(\d+)""#)
    private static let szAnyTagRegex = try? NSRegularExpression(pattern: #"<w:sz(?:Cs)?\b[^>]*/>"#)
    private static let rStyleTagRegex = try? NSRegularExpression(pattern: #"<w:rStyle\b[^>]*/>"#)
    private static let lateRunPropertyRegex = try? NSRegularExpression(pattern: "<w:(?:highlight|u|effect|bdr|shd|fitText|vertAlign|rtl|cs|em|lang)\\b")
    private static let bareRunOpenRegex = try? NSRegularExpression(pattern: #"<w:r(?:\s+(?:[^<>/"]|"[^<>"]*")*(?<!/))?>(?!\s*<w:rPr\b)"#)
    private static let xmlTokenRegex = try? NSRegularExpression(pattern: "</?([A-Za-z_][A-Za-z0-9_.:-]*)(?:\\s[^<>]*?)?/?>", options: [.dotMatchesLineSeparators])
    private static let ignoreVisibleTextRegex = try? NSRegularExpression(pattern: #"<mc:Fallback\b[^>]*>.*?</mc:Fallback>|<w:delText\b[^>]*>.*?</w:delText>|<w:instrText\b[^>]*>.*?</w:instrText>"#, options: [.dotMatchesLineSeparators])
    private static let visibleTextNodeRegex = try? NSRegularExpression(pattern: #"<(?:w|m):t(?:\s[^<>]*)?>(.*?)</(?:w|m):t>|(<w:(?:tab|br|cr)\b[^<>]*/?>|</w:(?:p|tc|tr)>)"#, options: [.dotMatchesLineSeparators])
    private static let multiSpaceRegex = try? NSRegularExpression(pattern: "\\s+")
    private static let safePOpenRegex = try? NSRegularExpression(pattern: #"<w:p(?:\s+(?:[^<>/"]|"[^<>"]*")*(?<!/))?>"#)
    private static let pPrBlockRegex = try? NSRegularExpression(pattern: #"<w:pPr\b[^>]*>.*?</w:pPr>"#, options: [.dotMatchesLineSeparators])
    private static let pPrSelfCloseRegex = try? NSRegularExpression(pattern: #"<w:pPr\b[^>]*/>"#)
    private static let pPrPrefixRegex = try? NSRegularExpression(pattern: #"^\s*(<w:pPr\b[^>]*>.*?</w:pPr>|<w:pPr\b[^>]*/>)"#, options: [.dotMatchesLineSeparators])
    private static let numPrBlockRegex = try? NSRegularExpression(pattern: #"<w:numPr\b[^>]*>.*?</w:numPr>"#, options: [.dotMatchesLineSeparators])
    private static let numPrAnyRegex = try? NSRegularExpression(pattern: #"<w:numPr\b[^>]*>.*?</w:numPr>|<w:numPr\b[^>]*/>"#, options: [.dotMatchesLineSeparators])
    private static let tabsBlockRegex = try? NSRegularExpression(pattern: #"<w:tabs\b[^>]*>.*?</w:tabs>|<w:tabs\b[^>]*/>"#, options: [.dotMatchesLineSeparators])
    private static let pStyleTagRegex = try? NSRegularExpression(pattern: #"<w:pStyle\b[^>]*/>"#)
    private static let indTagRegex = try? NSRegularExpression(pattern: #"<w:ind\b[^>]*/>"#)
    private static let spacingTagRegex = try? NSRegularExpression(pattern: #"<w:spacing\b[^>]*/>"#)
    private static let jcTagRegex = try? NSRegularExpression(pattern: #"<w:jc\b[^>]*/>"#)
    private static let keepTagRegex = try? NSRegularExpression(pattern: #"<w:(?:keepNext|keepLines|pageBreakBefore)\b[^>]*/>|<w:(?:keepNext|keepLines|pageBreakBefore)\b[^>]*>.*?</w:(?:keepNext|keepLines|pageBreakBefore)>"#, options: [.dotMatchesLineSeparators])
    private static let extentCyRegex = try? NSRegularExpression(pattern: #"<wp:extent\b[^>]*\bcy="(\d+)""#)
    private static let styleHeightPtRegex = try? NSRegularExpression(pattern: #"height\s*:\s*([0-9]+(?:\.[0-9]+)?)\s*pt"#, options: [.caseInsensitive])
    private static let styleWidthPtRegex = try? NSRegularExpression(pattern: #"width:([0-9\.]+)pt"#)
    private static let trBlockRegex = try? NSRegularExpression(pattern: #"<w:tr\b[^>]*>.*?</w:tr>"#, options: [.dotMatchesLineSeparators])
    private static let tcBlockRegex = try? NSRegularExpression(pattern: #"<w:tc\b[^>]*>.*?</w:tc>"#, options: [.dotMatchesLineSeparators])
    private static let pBlockRegex = try? NSRegularExpression(pattern: #"<w:p\b[^>]*>.*?</w:p>|<w:p\b[^>]*/>"#, options: [.dotMatchesLineSeparators])
    private static let tTagCaptureRegex = try? NSRegularExpression(pattern: #"<w:t(?:\s+[^>]*)?>(.*?)</w:t>"#, options: [.dotMatchesLineSeparators])
    private static let tTagWithAttrsCaptureRegex = try? NSRegularExpression(pattern: #"<w:t\b([^>]*)>(.*?)</w:t>"#, options: [.dotMatchesLineSeparators])
    private static let tTagFullRegex = try? NSRegularExpression(pattern: "<w:t\\b[^>]*>.*?</w:t>", options: [.dotMatchesLineSeparators])
    private static let emptyRunRegex = try? NSRegularExpression(pattern: #"<w:r\b[^>]*>(?:\s*(?:<w:rPr\b[^>]*/>|<w:rPr\b[^>]*>.*?</w:rPr>))?\s*</w:r>"#, options: [.dotMatchesLineSeparators])
    private static let emptyTextOnlyRunRegex = try? NSRegularExpression(pattern: #"<w:r\b[^>]*>\s*<w:t(?:\s+[^>]*)?>\s*</w:t>\s*</w:r>"#)
    private static let leadingWhitespaceRunRegex = try? NSRegularExpression(pattern: #"^\s*<w:r\b[^>]*>(?:(?!</w:r>).)*?</w:r>\s*"#, options: [.dotMatchesLineSeparators])
    private static let trailingWhitespaceRunRegex = try? NSRegularExpression(pattern: #"\s*<w:r\b[^>]*>(?:(?!</w:r>).)*?</w:r>\s*$"#, options: [.dotMatchesLineSeparators])
    private static let leadingTabsInRunRegex = try? NSRegularExpression(pattern: #"^(<w:r\b[^>]*>(?:\s*(?:<w:rPr\b[^>]*>(?:(?!</w:rPr>).)*</w:rPr>|<w:rPr\b[^>]*/>))?)(?:\s*(?:<w:t\b[^>]*>\s*</w:t>|<w:t\b[^>]*/>|<w:tab\b[^<>]*/>))+"#, options: [.dotMatchesLineSeparators])
    private static let leadingSpacesInFirstTRegex = try? NSRegularExpression(pattern: #"^(<w:r\b[^>]*>(?:\s*(?:<w:rPr\b[^>]*>(?:(?!</w:rPr>).)*</w:rPr>|<w:rPr\b[^>]*/>))?\s*<w:t(?:\s[^<>]*)?>)\s+"#, options: [.dotMatchesLineSeparators])
    private static let trailingTabsInRunRegex = try? NSRegularExpression(pattern: #"(?:\s*(?:<w:tab\b[^<>]*/>|<w:t\b[^>]*>\s*</w:t>|<w:t\b[^>]*/>))+\s*(</w:r>)$"#, options: [.dotMatchesLineSeparators])
    private static let anyTabTagRegex = try? NSRegularExpression(pattern: #"<w:tab\b[^<>]*/>"#)
    private static let tabRunStripRegex = try? NSRegularExpression(pattern: #"<w:r\b[^>]*>(?:(?!</w:r>).)*?<w:tab\b[^>]*/>(?:(?!</w:r>).)*?</w:r>"#, options: [.dotMatchesLineSeparators])
    private static let trailingMultiSpaceRegex = try? NSRegularExpression(pattern: #"(\s{2,})(</w:t>)"#, options: [.dotMatchesLineSeparators])
    private static let underlineRegex = try? NSRegularExpression(pattern: "<w:u\\b[^>]*/>|<w:u\\b[^>]*>.*?</w:u>", options: [.dotMatchesLineSeparators])
    private static let colorTagRegex = try? NSRegularExpression(pattern: #"<w:color\b[^>]*\bw:val=["']([^"']+)["'][^>]*/>|<w:color\b[^>]*\bw:val=["']([^"']+)["'][^>]*>\s*</w:color>"#, options: [.caseInsensitive])
    private static let deThiPagesRegex = try? NSRegularExpression(pattern: #"\(Đề thi có\s*\d*\s*trang\)"#, options: [.caseInsensitive])
    private static let trailingPageBreakParagraphRegex = try? NSRegularExpression(pattern: #"<w:p\b[^>]*>(?:(?!</w:p>).)*<w:br\b(?=[^>]*w:type="page")[^>]*/>(?:(?!</w:p>).)*</w:p>\s*$"#, options: [.dotMatchesLineSeparators])
    private static let examCodeRegex = try? NSRegularExpression(pattern: "Mã đề\\s+\\d+")
    private static let sbdRegex = try? NSRegularExpression(pattern: "(?i)Số\\s*báo\\s*danh")
    private static let durationValueRegex = try? NSRegularExpression(pattern: "(?i)(Thời\\s*gian\\s*(?:làm\\s*bài)?\\s*:\\s*)\\d+")
    private static let questionNumberDetectRegex = try? NSRegularExpression(pattern: #"^(?:Câu|Question|Bài)\s*(\d+)(?:\s*\([^)]*\))?\s*[:：.]"#, options: [.caseInsensitive])
    private static let questionStripLabelRegex = try? NSRegularExpression(pattern: #"^\s*(?:Câu|Question|Bài)\s*(?:\d+\s*([:：.])?|([:：.]))\s*(?:(\([^)]*(?:điểm|đ|diem)[^)]*\))\s*([:：.]?)\s*)?"#, options: [.caseInsensitive])
    private static let partIdRegex = try? NSRegularExpression(pattern: #"(?:^|[\s\n\t]+)phan\s*([1-4]|iv|iii|ii|i)\b"#, options: [.caseInsensitive])
    private static let firstParagraphInsertRegex = try? NSRegularExpression(pattern: #"<w:p(?:\s+[^<>]*)?/>|<w:p(?:\s+[^<>]*(?<!/))?>(?:\s*(?:<w:pPr\b[^>]*/>|<w:pPr\b[^>]*>.*?</w:pPr>))?"#, options: [.dotMatchesLineSeparators])
    private static let imageRunRegex = try? NSRegularExpression(pattern: #"(<w:r\b[^>]*>(?:(?!</w:r>).)*?(?:<w:drawing\b|<w:pict\b|<pic:pic\b).*?</w:r>)"#, options: [.dotMatchesLineSeparators])
    private static let imageDepthTokenRegex = try? NSRegularExpression(pattern: #"</?(w:p|w:hyperlink|mc:AlternateContent)(?:\s[^<>]*?)?/?>"#)
    private static let pCloseOrOpenRegex = try? NSRegularExpression(pattern: #"</?(?:w:p)(?:\s[^<>]*?)?/?>"#)
    private static let tcCloseOrOpenRegex = try? NSRegularExpression(pattern: #"</?(w:tc)(?:\s[^<>]*?)?/?>"#)
    private static let inlineOptionCheckRegex = try? NSRegularExpression(pattern: #"(?:^|[\s\t]+|(?<=[;)\],])|(?<=\p{Ll}\.))([B-D]\s*[:.]|[b-d]\s*[:\)])"#)
    private static let inlineOptionCheckAllowDotRegex = try? NSRegularExpression(pattern: #"(?:^|[\s\t]+|(?<=[;)\],])|(?<=\p{Ll}\.))([B-D]\s*[:.]|[b-d]\s*[:\)\.])"#)
    private static let splitLabelMcRegex = try? NSRegularExpression(pattern: #"(?:^|[\s\t\n]+|(?<=[;)\],])|(?<=\p{Ll}\.))([B-D]\s*[:.])"#)
    private static let splitLabelTfRegex = try? NSRegularExpression(pattern: #"(?:^|[\s\t\n]+|(?<=[;)\],])|(?<=\p{Ll}\.))([b-d]\s*[:\)\.])"#)
    private static let optStartMcRegex = try? NSRegularExpression(pattern: #"^\s*([A-D])\s*[:.]"#)
    private static let optStartTfRegex = try? NSRegularExpression(pattern: #"^\s*([a-d])\s*[:\)\.]"#)
    private static let optSingleMcRegex = try? NSRegularExpression(pattern: #"^\s*([A-D])\s*$"#)
    private static let optSingleTfRegex = try? NSRegularExpression(pattern: #"^\s*([a-d])\s*$"#)
    private static let choiceTextMcRegex = try? NSRegularExpression(pattern: #"^([A-D])\.\s*(.*)$"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
    private static let choiceTextTfRegex = try? NSRegularExpression(pattern: #"^([a-d])[\)\.]\s*(.*)$"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
    private static let choiceStripMcRegex = try? NSRegularExpression(pattern: #"^\s*[A-Da-d]\s*[:.]\s*"#)
    private static let choiceStripTfRegex = try? NSRegularExpression(pattern: #"^\s*[A-Da-d]\s*[:\)\.]\s*"#)
    private static let splitChoiceMcRegex = try? NSRegularExpression(pattern: #"^\s*([A-D])[.:]"#, options: [.caseInsensitive])
    private static let splitChoiceTfRegex = try? NSRegularExpression(pattern: #"^\s*([a-d])[\).]"#, options: [.caseInsensitive])
    private static let answerKeyPrefixRegex = try? NSRegularExpression(pattern: #"^(?:[A-D]\s*[:.]|(?:Đáp\s*án(?:\s*đúng)?|ĐÁP\s*ÁN(?:\s*ĐÚNG)?|DAP\s*AN(?:\s*DUNG)?|Đ/?A|DA|Key|KEY|KQ|Kết\s*quả|KẾT\s*QUẢ|Trả\s*lời|TRẢ\s*LỜI)\s*[:：.-]?)"#, options: [.caseInsensitive])
    private static let answerKeyNumberRegex = try? NSRegularExpression(pattern: #"^-?\d+(?:[,.]\d+)?(?:\s*[a-zA-Z%°/]+)?$"#)
    private static let instrSplitRegex = try? NSRegularExpression(pattern: #"(?:^|[\n\r]|(?<=[.?!:;])\s*)(?:Câu|Question|Bài)\s*(\d+)(?:\s*\([^)]*\))?\s*[:：.]"#)
    private static let footerRelTagRegex = try? NSRegularExpression(pattern: "<Relationship\\b(?=[^>]*Type=\"[^\"]*/footer\")[^>]*/>", options: [.dotMatchesLineSeparators])
    private static let footerDefaultRefRegex = try? NSRegularExpression(pattern: #"<w:footerReference\b[^>]*w:type="default"[^>]*r:id="([^"]+)""#)
    private static let maxRelIdRegex = try? NSRegularExpression(pattern: "\\bId=\"rId(\\d+)\"")
    private static let headerRefTagRegex = try? NSRegularExpression(pattern: #"<w:headerReference\b[^>]*/>"#)
    private static let pgBordersBlockRegex = try? NSRegularExpression(pattern: #"<w:pgBorders\b[^>]*>.*?</w:pgBorders>"#, options: [.dotMatchesLineSeparators])
    private static let appPagesRegex = try? NSRegularExpression(pattern: "<Pages>(\\d+)</Pages>")
    private static let fldSimplePagesRegex = try? NSRegularExpression(pattern: #"<w:fldSimple\b[^>]*w:instr="[^"]*(?:SECTIONPAGES|NUMPAGES)[^"]*"[^>]*>.*?<w:t[^>]*>(\d+)</w:t>"#, options: [.dotMatchesLineSeparators])
    private static let fldSimpleSectionReplaceRegex = try? NSRegularExpression(pattern: "(<w:fldSimple\\b[^>]*w:instr=\"SECTIONPAGES\"[^>]*>.*?<w:t[^>]*>)(.*?)(</w:t>.*?</w:fldSimple>)", options: [.dotMatchesLineSeparators])
    private static let fldBeginRegex = try? NSRegularExpression(pattern: "<w:fldChar\\b(?=[^>]*w:fldCharType=\"begin\")[^>]*/>")
    private static let fldEndRegex = try? NSRegularExpression(pattern: "<w:fldChar\\b(?=[^>]*w:fldCharType=\"end\")[^>]*/>")
    private static let rightTabRegex = try? NSRegularExpression(pattern: "<w:tab\\b(?=[^>]*w:val=\"right\")[^>]*/>")
    private static let tabPosAttrRegex = try? NSRegularExpression(pattern: "w:pos=\"\\d+\"")
    private static let gridColRegex = try? NSRegularExpression(pattern: "<w:gridCol\\b[^>]*/>")
    private static let widthAttrRegex = try? NSRegularExpression(pattern: "w:w=\"(\\d+)\"")
    private static let dotsShortRegex = try? NSRegularExpression(pattern: "\\.{3,}")
    private static let updateFieldsTagRegex = try? NSRegularExpression(pattern: "<w:updateFields\\b[^>]*/>")
    private static let qrCIContext = CIContext()
    @MainActor
    static func chooseAndExportWord(
        variants: [MixedVariant],
        sourceName: String,
        sourceURL: URL? = nil,
        info: ExamExportInfo = ExamExportInfo(),
        onSuccess: ((URL) -> Void)? = nil
    ) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MMix-\(URL(fileURLWithPath: sourceName).deletingPathExtension().lastPathComponent).docx"
        panel.allowedContentTypes = [UTType(filenameExtension: "docx") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if let sourceURL {
                let access = sourceURL.startAccessingSecurityScopedResource()
                defer { if access { sourceURL.stopAccessingSecurityScopedResource() } }
                try exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: info, to: url)
            } else {
                try exportDocx(variants: variants, info: info, to: url)
            }
            onSuccess?(url)
        } catch { showError(error) }
    }

    @MainActor
    static func chooseAndExportAnswers(
        variants: [MixedVariant],
        sourceName: String,
        onSuccess: ((URL) -> Void)? = nil
    ) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MMix-Dap-an-\(URL(fileURLWithPath: sourceName).deletingPathExtension().lastPathComponent).xlsx"
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try exportAnswerXLSX(variants: variants, to: url)
            onSuccess?(url)
        } catch { showError(error) }
    }

    @MainActor
    static func choosePackageDestination(asZip: Bool) -> URL? {
        if asZip {
            let panel = NSSavePanel()
            panel.title = "Xuất gói đề thi TNMaker (File ZIP)"
            panel.nameFieldStringValue = "TNMaker.zip"
            panel.allowedContentTypes = [UTType.zip]
            guard panel.runModal() == .OK else { return nil }
            return panel.url
        } else {
            let panel = NSOpenPanel()
            panel.title = "Chọn thư mục lưu gói đề thi"
            panel.prompt = "Lưu gói đề vào đây"
            panel.message = "Chọn thư mục bạn muốn lưu (MMix sẽ tạo thư mục con chứa các file đề Word, đáp án Excel và mã QR TNMaker)"
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK else { return nil }
            return panel.url
        }
    }

    @MainActor
    static func chooseAndExportPackage(
        variants: [MixedVariant],
        sourceName: String,
        sourceURL: URL? = nil,
        info: ExamExportInfo = ExamExportInfo(),
        asZip: Bool,
        onSuccess: ((URL) -> Void)? = nil
    ) {
        guard let destinationURL = choosePackageDestination(asZip: asZip) else { return }
        do {
            let outputURL = try exportPackage(
                variants: variants,
                sourceName: sourceName,
                sourceURL: sourceURL,
                info: info,
                asZip: asZip,
                to: destinationURL
            )
            onSuccess?(outputURL)
        } catch {
            showError(error)
        }
    }

    /// Exports all variant DOCX files, the combined DOCX, answer XLSX, and QR codes to a ZIP or folder.
    @discardableResult
    static func exportPackage(
        variants: [MixedVariant],
        sourceName: String,
        sourceURL: URL? = nil,
        info: ExamExportInfo = ExamExportInfo(),
        asZip: Bool,
        to destinationURL: URL
    ) throws -> URL {
        try exportPackageWithReport(
            variants: variants,
            sourceName: sourceName,
            sourceURL: sourceURL,
            info: info,
            asZip: asZip,
            to: destinationURL
        ).url
    }

    /// Exports all variant DOCX files, the combined DOCX, answer XLSX, and QR codes to a ZIP or folder,
    /// using one uniform layout profile chosen for the entire export batch.
    static func exportPackageWithReport(
        variants: [MixedVariant],
        sourceName: String,
        sourceURL: URL? = nil,
        info: ExamExportInfo = ExamExportInfo(),
        asZip: Bool,
        to destinationURL: URL
    ) throws -> (url: URL, summary: DocxExportLayoutSummary) {
        let fm = FileManager.default
        let baseName = URL(fileURLWithPath: sourceName).deletingPathExtension().lastPathComponent
        let cleanBase = baseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "DeThi" : baseName

        let targetDir: URL
        if asZip {
            targetDir = fm.temporaryDirectory.appendingPathComponent("MMixPackage-\(UUID().uuidString)")
        } else {
            let timestamp = Int(Date().timeIntervalSince1970 * 1000)
            targetDir = destinationURL.appendingPathComponent("\(cleanBase)_\(timestamp)", isDirectory: true)
        }
        try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        defer {
            if asZip {
                try? fm.removeItem(at: targetDir)
            }
        }

        let access = sourceURL?.startAccessingSecurityScopedResource() ?? false
        defer { if access { sourceURL?.stopAccessingSecurityScopedResource() } }

        let combinedSummary: DocxExportLayoutSummary
        if let sourceURL {
            let context = try prepareTemplateExportContext(
                sourceURL: sourceURL,
                variants: variants,
                info: info,
                forcedProfile: nil
            )
            defer { try? fm.removeItem(at: context.templateDir) }
            combinedSummary = context.summary
            try writeTemplateDocxPackage(
                from: context,
                renderedBodies: context.renderedBodies,
                to: targetDir.appendingPathComponent("Đề gộp tất cả các mã đề.docx")
            )
            for item in context.renderedBodies {
                let codeStr = item.code < 1000 ? String(format: "%03d", item.code) : String(item.code)
                let docxURL = targetDir.appendingPathComponent("Mã đề \(codeStr).docx")
                try writeTemplateDocxPackage(
                    from: context,
                    renderedBodies: [item],
                    to: docxURL
                )
            }
        } else {
            let selection = selectUniformPlainProfile(variants: variants, info: info)
            combinedSummary = try writePlainDocx(
                variants: variants,
                info: info,
                selection: selection,
                to: targetDir.appendingPathComponent("Đề gộp tất cả các mã đề.docx")
            )
            let forcedProfile = combinedSummary.chosenProfile
            for (index, variant) in variants.enumerated() {
                let codeStr = variant.code < 1000 ? String(format: "%03d", variant.code) : String(variant.code)
                let docxURL = targetDir.appendingPathComponent("Mã đề \(codeStr).docx")
                let singleSelection = (
                    profile: forcedProfile,
                    counts: [selection.counts.indices.contains(index) ? selection.counts[index] : (variant.code, 1)]
                )
                _ = try writePlainDocx(
                    variants: [variant],
                    info: info,
                    selection: singleSelection,
                    to: docxURL
                )
            }
        }

        let answersURL = targetDir.appendingPathComponent("Đáp án.xlsx")
        try exportAnswerXLSX(variants: variants, to: answersURL)

        try exportTNMakerQRCodes(variants: variants, toDirectory: targetDir)

        guard asZip else {
            return (targetDir, combinedSummary)
        }

        try? fm.removeItem(at: destinationURL)
        let stderrPipe = Pipe()
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", "--sequesterRsrc", targetDir.path, destinationURL.path]
        zip.standardError = stderrPipe
        try zip.run()
        let errorData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        zip.waitUntilExit()

        guard zip.terminationStatus == 0, fm.fileExists(atPath: destinationURL.path) else {
            try? fm.removeItem(at: destinationURL)
            let detail = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let message = detail.isEmpty
                ? "Không thể tạo file nén .zip cho gói đề thi."
                : "Không thể tạo file nén .zip cho gói đề thi: \(detail)"
            throw NSError(domain: "MMix", code: 9, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return (destinationURL, combinedSummary)
    }

    static func exportDocx(variants: [MixedVariant], info: ExamExportInfo, to outputURL: URL) throws {
        _ = try exportDocxWithReport(variants: variants, info: info, to: outputURL)
    }

    @discardableResult
    static func exportDocxWithReport(
        variants: [MixedVariant],
        info: ExamExportInfo,
        forcedProfile: DocxLayoutProfile? = nil,
        to outputURL: URL
    ) throws -> DocxExportLayoutSummary {
        let selection: (profile: DocxLayoutProfile, counts: [(code: Int, pages: Int)])
        if let forcedProfile {
            selection = (
                forcedProfile,
                variants.map { ($0.code, estimateA4PageCount(forBodyXML: plainVariantBodyXML($0, info: info, profile: forcedProfile), sectionXML: defaultA4SectionXML(profile: forcedProfile), profile: forcedProfile)) }
            )
        } else {
            selection = selectUniformPlainProfile(variants: variants, info: info)
        }
        return try writePlainDocx(variants: variants, info: info, selection: selection, to: outputURL)
    }

    @discardableResult
    private static func writePlainDocx(
        variants: [MixedVariant],
        info: ExamExportInfo,
        selection: (profile: DocxLayoutProfile, counts: [(code: Int, pages: Int)]),
        to outputURL: URL
    ) throws -> DocxExportLayoutSummary {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("MMixExport-\(UUID().uuidString)")
        try fm.createDirectory(at: dir.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("word/_rels"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let files = [
            "[Content_Types].xml": contentTypes,
            "_rels/.rels": rootRelationships,
            "word/document.xml": documentXML(variants: variants, info: info, profile: selection.profile),
            "word/_rels/document.xml.rels": documentRelationships
        ]
        for (path, text) in files {
            let destination = dir.appendingPathComponent(path)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: destination, options: .atomic)
        }
        try? fm.removeItem(at: outputURL)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qr", outputURL.path, "."]
        zip.currentDirectoryURL = dir
        zip.standardError = FileHandle.nullDevice
        try zip.run(); zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw NSError(domain: "MMix", code: 1, userInfo: [NSLocalizedDescriptionKey: "Không thể tạo file Word."]) }
        return DocxExportLayoutSummary(
            layoutMode: info.pageFitMode,
            chosenFontSizePt: selection.profile.fontSizePt,
            variantEstimatedPages: selection.counts,
            chosenProfile: selection.profile
        )
    }

    static func exportTemplateDocx(sourceURL: URL, variants: [MixedVariant], info: ExamExportInfo, to outputURL: URL) throws {
        _ = try exportTemplateDocxWithReport(sourceURL: sourceURL, variants: variants, info: info, to: outputURL)
    }

    @discardableResult
    static func exportTemplateDocxWithReport(
        sourceURL: URL,
        variants: [MixedVariant],
        info: ExamExportInfo,
        forcedProfile: DocxLayoutProfile? = nil,
        to outputURL: URL
    ) throws -> DocxExportLayoutSummary {
        let context = try prepareTemplateExportContext(
            sourceURL: sourceURL,
            variants: variants,
            info: info,
            forcedProfile: forcedProfile
        )
        defer { try? FileManager.default.removeItem(at: context.templateDir) }
        try writeTemplateDocxPackage(
            from: context,
            renderedBodies: context.renderedBodies,
            to: outputURL
        )
        return context.summary
    }

    private struct TemplateExportContext {
        let templateDir: URL
        let prefix: String
        let originalSection: String
        let finalSuffixTail: String
        let relationshipsXML: String
        let allFooters: [(id: String, target: String)]
        let primaryFooter: (id: String, target: String)?
        let footerTarget: String
        let originalFooter: String
        let templatePages: Int
        let hasOriginalFirstHeader: Bool
        let hasOriginalDefaultHeader: Bool
        let hasOriginalTitlePg: Bool
        let profile: DocxLayoutProfile
        let info: ExamExportInfo
        let renderedBodies: [(code: Int, body: String, estimatedPages: Int)]
        let summary: DocxExportLayoutSummary
    }

    private static func prepareTemplateExportContext(
        sourceURL: URL,
        variants: [MixedVariant],
        info: ExamExportInfo,
        forcedProfile: DocxLayoutProfile?
    ) throws -> TemplateExportContext {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("MMixTemplateExport-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var shouldCleanupDir = true
        defer {
            if shouldCleanupDir {
                try? fm.removeItem(at: dir)
            }
        }
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-q", sourceURL.path, "-d", dir.path]
        unzip.standardError = FileHandle.nullDevice
        try unzip.run(); unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw NSError(domain: "MMix", code: 2, userInfo: [NSLocalizedDescriptionKey: "Không thể mở file Word mẫu."]) }

        let documentURL = dir.appendingPathComponent("word/document.xml")
        let original = try String(contentsOf: documentURL, encoding: .utf8)
        guard let bodyStart = original.range(of: "<w:body>"),
              let sectionStart = original.range(of: "<w:sectPr", range: bodyStart.upperBound..<original.endIndex),
              let bodyEnd = original.range(of: "</w:body>", range: sectionStart.lowerBound..<original.endIndex) else {
            throw NSError(domain: "MMix", code: 3, userInfo: [NSLocalizedDescriptionKey: "File Word mẫu không có phần nội dung hợp lệ."])
        }
        let prefix = String(original[..<bodyStart.upperBound])
        let body = String(original[bodyStart.upperBound..<sectionStart.lowerBound])
        guard let originalSectionEnd = sectionEnd(in: original, startingAt: sectionStart.lowerBound) else {
            throw NSError(domain: "MMix", code: 6, userInfo: [NSLocalizedDescriptionKey: "Không đọc được cấu hình trang của file Word mẫu."])
        }
        let originalSection = String(original[sectionStart.lowerBound..<originalSectionEnd])
        let finalSuffixTail = String(original[bodyEnd.lowerBound...])
        let codes = variants.isEmpty ? [1201] : variants.map(\.code)
        let relationshipsURL = dir.appendingPathComponent("word/_rels/document.xml.rels")
        let relationshipsXML = try String(contentsOf: relationshipsURL, encoding: .utf8)
        let allFooters = footerRelationships(in: relationshipsXML)
        let primaryFooter = preferredFooterRelationship(in: allFooters, sectionXML: originalSection)
        let footerTarget = primaryFooter?.target ?? "footer1.xml"
        let wordDir = dir.appendingPathComponent("word", isDirectory: true).standardizedFileURL
        let originalFooterURL = wordDir.appendingPathComponent(footerTarget).standardizedFileURL
        let originalFooter = originalFooterURL.path.hasPrefix(wordDir.path + "/")
            ? ((try? String(contentsOf: originalFooterURL, encoding: .utf8)) ?? "")
            : ""
        let templatePages = detectDocumentPageCount(in: dir, documentXML: original, footerXML: originalFooter)
        let hasOriginalFirstHeader = originalSection.range(of: #"<w:headerReference\b[^>]*w:type="first""#, options: .regularExpression) != nil
        let hasOriginalDefaultHeader = originalSection.range(of: #"<w:headerReference\b[^>]*w:type="default""#, options: .regularExpression) != nil
        let hasOriginalTitlePg = originalSection.contains("<w:titlePg")

        let parsedTemplate = parseTemplateBody(body)
        let selection: (profile: DocxLayoutProfile, renderedBodies: [(code: Int, body: String, estimatedPages: Int)])
        if let forcedProfile {
            let forcedSection = adjustedSectionProperties(originalSection, footerID: "rId0", headerID: nil, startsAtOne: true, nextPage: false, profile: forcedProfile, fitMode: info.pageFitMode)
            let rendered = codes.map { code -> (code: Int, body: String, estimatedPages: Int) in
                let variant = variants.first(where: { $0.code == code })
                let renderedBody = sanitizeDocumentBody(renderTemplateBody(
                    body,
                    variant: variant,
                    info: info,
                    code: code,
                    pageCount: templatePages,
                    profile: forcedProfile,
                    sectionXML: forcedSection,
                    preparsedTemplate: parsedTemplate
                ))
                let est = estimateA4PageCount(
                    forBodyXML: renderedBody,
                    sectionXML: forcedSection,
                    profile: forcedProfile
                )
                return (code, renderedBody, est)
            }
            selection = (forcedProfile, rendered)
        } else {
            let selected = selectUniformTemplateProfile(
                body: body,
                parsedTemplate: parsedTemplate,
                variants: variants,
                codes: codes,
                info: info,
                originalSection: originalSection,
                templatePages: templatePages
            )
            selection = (
                selected.profile,
                selected.renderedBodies.map { ($0.code, sanitizeDocumentBody($0.body), $0.estimatedPages) }
            )
        }

        let summary = DocxExportLayoutSummary(
            layoutMode: info.pageFitMode,
            chosenFontSizePt: selection.profile.fontSizePt,
            variantEstimatedPages: selection.renderedBodies.map { ($0.code, $0.estimatedPages) },
            chosenProfile: selection.profile
        )
        shouldCleanupDir = false
        return TemplateExportContext(
            templateDir: dir,
            prefix: prefix,
            originalSection: originalSection,
            finalSuffixTail: finalSuffixTail,
            relationshipsXML: relationshipsXML,
            allFooters: allFooters,
            primaryFooter: primaryFooter,
            footerTarget: footerTarget,
            originalFooter: originalFooter,
            templatePages: templatePages,
            hasOriginalFirstHeader: hasOriginalFirstHeader,
            hasOriginalDefaultHeader: hasOriginalDefaultHeader,
            hasOriginalTitlePg: hasOriginalTitlePg,
            profile: selection.profile,
            info: info,
            renderedBodies: selection.renderedBodies,
            summary: summary
        )
    }

    private static func writeTemplateDocxPackage(
        from context: TemplateExportContext,
        renderedBodies: [(code: Int, body: String, estimatedPages: Int)],
        to outputURL: URL
    ) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("MMixTemplateStage-\(UUID().uuidString)")
        try fm.copyItem(at: context.templateDir, to: dir)
        defer { try? fm.removeItem(at: dir) }

        let profile = context.profile
        let info = context.info
        let originalSection = context.originalSection
        let effectiveSectionForMetrics = adjustedSectionProperties(
            originalSection,
            footerID: context.primaryFooter?.id ?? "rIdFooterDefault",
            headerID: nil,
            startsAtOne: true,
            nextPage: false,
            profile: profile,
            fitMode: info.pageFitMode
        )
        let footerTabPosition = rightTextMargin(in: effectiveSectionForMetrics)

        let needBlankFirstHeader = !context.hasOriginalFirstHeader && (context.hasOriginalTitlePg || !context.hasOriginalDefaultHeader)
        var nextRelationshipNumber = maxRelationshipNumber(in: context.relationshipsXML) + 1
        var footerEntries: [(code: Int, relationshipID: String, fileName: String)] = []
        var headerEntries: [(code: Int, relationshipID: String, fileName: String)] = []
        var additionalRelationships = ""
        let originalFooterRels = dir.appendingPathComponent("word/_rels/\(URL(fileURLWithPath: context.footerTarget).lastPathComponent).rels")
        let hasOriginalFooterRels = fm.fileExists(atPath: originalFooterRels.path)

        for (index, item) in renderedBodies.enumerated() {
            let code = item.code
            let reportedPages = reportedExamPageCount(
                templatePages: context.templatePages,
                estimatedPages: item.estimatedPages,
                profile: profile,
                fitMode: info.pageFitMode
            )
            let relationshipID = "rId\(nextRelationshipNumber)"
            nextRelationshipNumber += 1
            let fileName = "footer_mmix_\(UUID().uuidString.prefix(8))_\(index + 1).xml"
            footerEntries.append((code, relationshipID, fileName))
            additionalRelationships += "<Relationship Id=\"\(relationshipID)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer\" Target=\"\(fileName)\"/>"
            let footerXML = normalizeTypography(
                in: cleanExamFormatting(
                    in: replacingPageFooter(in: context.originalFooter, code: code, rightTabPosition: footerTabPosition, pageCount: reportedPages, fontHalfPoints: profile.fontHalfPoints),
                    pageCount: reportedPages,
                    stripUnderlines: false,
                    stripManualPageBreaks: false
                ),
                profile: profile
            )
            try Data(footerXML.utf8).write(to: dir.appendingPathComponent("word/\(fileName)"), options: .atomic)
            if hasOriginalFooterRels {
                let copyTo = dir.appendingPathComponent("word/_rels/\(fileName).rels")
                try? fm.removeItem(at: copyTo)
                try fm.copyItem(at: originalFooterRels, to: copyTo)
            }

            if needBlankFirstHeader {
                let headerRelationshipID = "rId\(nextRelationshipNumber)"
                nextRelationshipNumber += 1
                let headerFileName = "header_mmix_\(UUID().uuidString.prefix(8))_\(index + 1).xml"
                headerEntries.append((code, headerRelationshipID, headerFileName))
                additionalRelationships += "<Relationship Id=\"\(headerRelationshipID)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/header\" Target=\"\(headerFileName)\"/>"
                try Data(blankFirstPageHeader().utf8).write(to: dir.appendingPathComponent("word/\(headerFileName)"), options: .atomic)
            }
        }

        let relationshipsURL = dir.appendingPathComponent("word/_rels/document.xml.rels")
        var updatedRelationships = context.relationshipsXML.replacingOccurrences(of: "</Relationships>", with: additionalRelationships + "</Relationships>")
        for oldFooter in context.allFooters {
            updatedRelationships = removingRelationship(id: oldFooter.id, from: updatedRelationships)
        }
        try Data(updatedRelationships.utf8).write(to: relationshipsURL, options: .atomic)

        let contentTypesURL = dir.appendingPathComponent("[Content_Types].xml")
        let wordDir = dir.appendingPathComponent("word", isDirectory: true).standardizedFileURL
        for oldFooter in context.allFooters {
            let oldFileName = URL(fileURLWithPath: oldFooter.target).lastPathComponent
            try removeFooterContentType(from: contentTypesURL, fileName: oldFileName)
            let oldFooterFile = wordDir.appendingPathComponent(oldFooter.target).standardizedFileURL
            if oldFooterFile.path.hasPrefix(wordDir.path + "/") {
                try? fm.removeItem(at: oldFooterFile)
            }
            try? fm.removeItem(at: dir.appendingPathComponent("word/_rels/\(oldFileName).rels"))
        }
        try addFooterContentTypes(to: contentTypesURL, fileNames: footerEntries.map { $0.fileName })
        if !headerEntries.isEmpty {
            try addHeaderContentTypes(to: contentTypesURL, fileNames: headerEntries.map { $0.fileName })
        }
        try disableUpdateFieldsPrompt(in: dir.appendingPathComponent("word/settings.xml"))

        var combinedChunks: [String] = []
        combinedChunks.reserveCapacity(renderedBodies.count * 2)
        var reportedPerVariant: [Int] = []
        for (index, item) in renderedBodies.enumerated() {
            if index > 0 {
                let previousFooter = footerEntries[index - 1]
                let previousHeaderID = headerEntries.indices.contains(index - 1) ? headerEntries[index - 1].relationshipID : nil
                combinedChunks.append(sectionBreak(
                    from: originalSection,
                    footerID: previousFooter.relationshipID,
                    headerID: previousHeaderID,
                    profile: profile,
                    fitMode: info.pageFitMode
                ))
            }
            let reportedPages = reportedExamPageCount(
                templatePages: context.templatePages,
                estimatedPages: item.estimatedPages,
                profile: profile,
                fitMode: info.pageFitMode
            )
            reportedPerVariant.append(reportedPages)
            combinedChunks.append(ensureBodyExamPageCount(in: item.body, pageCount: reportedPages, fontHalfPoints: profile.fontHalfPoints))
        }

        let lastFooter = footerEntries.last?.relationshipID ?? (context.primaryFooter?.id ?? "rIdFooterDefault")
        let lastHeader = headerEntries.last?.relationshipID
        let finalSection = adjustedSectionProperties(
            originalSection,
            footerID: lastFooter,
            headerID: lastHeader,
            startsAtOne: true,
            nextPage: renderedBodies.count > 1,
            profile: profile,
            fitMode: info.pageFitMode
        )
        let documentXML = context.prefix + combinedChunks.joined() + finalSection + context.finalSuffixTail
        try Data(documentXML.utf8).write(to: dir.appendingPathComponent("word/document.xml"), options: .atomic)

        let totalPagesForDoc = reportedPerVariant.reduce(0, +)
        updateAppXmlPages(in: dir.appendingPathComponent("docProps/app.xml"), pageCount: max(1, totalPagesForDoc))
        try? fm.removeItem(at: outputURL)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qr", outputURL.path, "."]
        zip.currentDirectoryURL = dir
        zip.standardError = FileHandle.nullDevice
        try zip.run(); zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw NSError(domain: "MMix", code: 4, userInfo: [NSLocalizedDescriptionKey: "Không thể đóng gói file Word mẫu."]) }
    }

    private static func selectUniformTemplateProfile(
        body: String,
        parsedTemplate: TemplateBody,
        variants: [MixedVariant],
        codes: [Int],
        info: ExamExportInfo,
        originalSection: String,
        templatePages: Int
    ) -> (profile: DocxLayoutProfile, renderedBodies: [(code: Int, body: String, estimatedPages: Int)]) {
        let candidates: [DocxLayoutProfile] = info.pageFitMode == .preserveTemplate
            ? [.preserveTemplate]
            : DocxLayoutProfile.a4FourPageCandidates

        var fallbackRendered: (profile: DocxLayoutProfile, renderedBodies: [(code: Int, body: String, estimatedPages: Int)])?
        for (candidateIndex, candidate) in candidates.enumerated() {
            let isLastCandidate = (candidateIndex == candidates.count - 1)
            let sectionForCandidate = adjustedSectionProperties(
                originalSection,
                footerID: "rId0",
                headerID: nil,
                startsAtOne: true,
                nextPage: false,
                profile: candidate,
                fitMode: info.pageFitMode
            )
            var rendered: [(code: Int, body: String, estimatedPages: Int)] = []
            var allFit = true
            for code in codes {
                let variant = variants.first(where: { $0.code == code })
                let renderedBody = renderTemplateBody(
                    body,
                    variant: variant,
                    info: info,
                    code: code,
                    pageCount: templatePages,
                    profile: candidate,
                    sectionXML: sectionForCandidate,
                    preparsedTemplate: parsedTemplate
                )
                let est = estimateA4PageCount(forBodyXML: renderedBody, sectionXML: sectionForCandidate, profile: candidate)
                if est > 4 {
                    allFit = false
                    if !isLastCandidate {
                        break
                    }
                }
                rendered.append((code, renderedBody, est))
            }
            if allFit {
                return (candidate, rendered)
            }
            if isLastCandidate {
                fallbackRendered = (candidate, rendered)
            }
        }
        return fallbackRendered ?? (.compact12pt, [])
    }

    private static func selectUniformPlainProfile(
        variants: [MixedVariant],
        info: ExamExportInfo
    ) -> (profile: DocxLayoutProfile, counts: [(code: Int, pages: Int)]) {
        let candidates: [DocxLayoutProfile] = info.pageFitMode == .preserveTemplate
            ? [.preserveTemplate]
            : DocxLayoutProfile.a4FourPageCandidates

        var fallback: (profile: DocxLayoutProfile, counts: [(code: Int, pages: Int)])?
        for candidate in candidates {
            let sectionXML = defaultA4SectionXML(profile: candidate)
            let counts = variants.map { variant -> (code: Int, pages: Int) in
                let bodyXML = plainVariantBodyXML(variant, info: info, profile: candidate)
                return (code: variant.code, pages: estimateA4PageCount(forBodyXML: bodyXML, sectionXML: sectionXML, profile: candidate))
            }
            fallback = (candidate, counts)
            if counts.allSatisfy({ $0.pages <= 4 }) {
                return (candidate, counts)
            }
        }
        return fallback ?? (.compact12pt, [])
    }

    private static func reportedExamPageCount(
        templatePages: Int,
        estimatedPages: Int,
        profile: DocxLayoutProfile,
        fitMode: DocxPageFitMode
    ) -> Int {
        if fitMode == .preserveTemplate {
            return max(1, templatePages)
        }
        if profile == .standard13pt && templatePages <= 4 && estimatedPages <= templatePages {
            return max(1, templatePages)
        }
        return max(1, estimatedPages)
    }

    private static func defaultA4SectionXML(profile: DocxLayoutProfile) -> String {
        "<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"\(profile.marginTopTwips)\" w:right=\"\(profile.marginRightTwips)\" w:bottom=\"\(profile.marginBottomTwips)\" w:left=\"\(profile.marginLeftTwips)\" w:header=\"\(profile.headerTwips)\" w:footer=\"\(profile.footerTwips)\" w:gutter=\"0\"/></w:sectPr>"
    }

    private static func intAttribute(_ name: String, in tag: String) -> Int? {
        guard let attrRange = tag.range(of: "\(name)=\"") else { return nil }
        if attrRange.lowerBound > tag.startIndex {
            let prev = tag[tag.index(before: attrRange.lowerBound)]
            if prev.isLetter || prev.isNumber || prev == "_" || prev == ":" || prev == "-" {
                return nil
            }
        }
        let digits = tag[attrRange.upperBound...].prefix(while: { $0.isNumber })
        return digits.isEmpty ? nil : Int(digits)
    }

    static func estimateA4PageCount(forBodyXML xml: String, sectionXML: String, profile: DocxLayoutProfile) -> Int {
        func firstTag(_ pattern: String) -> String? {
            guard let match = sectionXML.range(of: pattern, options: .regularExpression) else { return nil }
            return String(sectionXML[match])
        }

        let pgSz = firstTag("<w:pgSz\\b[^>]*/>")
        let pgMar = firstTag("<w:pgMar\\b[^>]*/>")
        let pageWidthTwips = Double(pgSz.flatMap { intAttribute("w:w", in: $0) } ?? 11906)
        let pageHeightTwips = Double(pgSz.flatMap { intAttribute("w:h", in: $0) } ?? 16838)
        let topTwips = Double(pgMar.flatMap { intAttribute("w:top", in: $0) } ?? profile.marginTopTwips)
        let bottomTwips = Double(pgMar.flatMap { intAttribute("w:bottom", in: $0) } ?? profile.marginBottomTwips)
        let leftTwips = Double(pgMar.flatMap { intAttribute("w:left", in: $0) } ?? profile.marginLeftTwips)
        let rightTwips = Double(pgMar.flatMap { intAttribute("w:right", in: $0) } ?? profile.marginRightTwips)
        let gutterTwips = Double(pgMar.flatMap { intAttribute("w:gutter", in: $0) } ?? 0)

        let contentWidthPt = max(300.0, (pageWidthTwips - leftTwips - rightTwips - gutterTwips) / 20.0)
        let contentHeightPt = max(500.0, (pageHeightTwips - topTwips - bottomTwips) / 20.0)
        let fontSizePt = Double(max(12, profile.fontSizePt))
        let defaultLineScale = Double(max(240, profile.lineSpacing240)) / 240.0
        let defaultLineHeightPt = fontSizePt * 1.15 * defaultLineScale
        let avgCharWidthPt = fontSizePt * 0.48

        func visualExtraHeightPt(in fragment: String) -> Double {
            var extraPt = 0.0
            let nsFrag = fragment as NSString
            if fragment.contains("<wp:extent"), let extentRegex = Self.extentCyRegex {
                for match in extentRegex.matches(in: fragment, range: NSRange(location: 0, length: nsFrag.length)) {
                    if let emu = Double(nsFrag.substring(with: match.range(at: 1))) {
                        extraPt = max(extraPt, min(contentHeightPt * 0.65, emu / 12700.0))
                    }
                }
            }
            if fragment.contains("height"), let styleRegex = Self.styleHeightPtRegex {
                for match in styleRegex.matches(in: fragment, range: NSRange(location: 0, length: nsFrag.length)) {
                    if let pt = Double(nsFrag.substring(with: match.range(at: 1))) {
                        extraPt += min(contentHeightPt * 0.65, pt)
                    }
                }
            }
            let mathCount = max(0, fragment.components(separatedBy: "<m:oMath").count - 1)
            if mathCount > 0 {
                extraPt += Double(mathCount) * 3.0
            }
            return extraPt
        }

        func paragraphHeightPt(_ pXML: String, availableWidthPt: Double) -> Double {
            var beforePt = 0.0
            var afterPt = 0.0
            var lineHeight = defaultLineHeightPt
            var indentPt = 0.0
            if pXML.contains("<w:spacing"), let spMatch = pXML.range(of: #"<w:spacing\b[^>]*/>"#, options: .regularExpression) {
                let sp = String(pXML[spMatch])
                if let b = intAttribute("w:before", in: sp) { beforePt = Double(b) / 20.0 }
                if let a = intAttribute("w:after", in: sp) { afterPt = Double(a) / 20.0 }
                if let l = intAttribute("w:line", in: sp) {
                    lineHeight = max(fontSizePt * 1.15, fontSizePt * 1.15 * Double(max(240, l)) / 240.0)
                }
            }
            if pXML.contains("<w:ind"), let indMatch = pXML.range(of: #"<w:ind\b[^>]*/>"#, options: .regularExpression) {
                let ind = String(pXML[indMatch])
                indentPt += Double(intAttribute("w:left", in: ind) ?? 0) / 20.0
                indentPt += Double(intAttribute("w:right", in: ind) ?? 0) / 20.0
            }

            let effectiveWidthPt = max(80.0, availableWidthPt - indentPt)
            let charsPerLine = max(12.0, floor(effectiveWidthPt / avgCharWidthPt))
            let tabCount = pXML.contains("<w:tab") ? max(0, pXML.components(separatedBy: "<w:tab/>").count - 1) : 0
            let explicitLineBreaks = pXML.contains("<w:br") ? max(0, pXML.components(separatedBy: "<w:br/>").count - 1) : 0
            let hasVisual = pXML.contains("<w:drawing") || pXML.contains("<w:pict")
            let rawText = visibleText(in: pXML).trimmingCharacters(in: .whitespacesAndNewlines)

            var lines = 1.0
            if !rawText.isEmpty {
                let estimatedTextWidthFactor = tabCount >= 2 ? 1.08 : 1.0
                let chars = Double(rawText.count) * estimatedTextWidthFactor
                lines = max(1.0, ceil(chars / charsPerLine)) + Double(explicitLineBreaks)
            } else if explicitLineBreaks > 0 {
                lines = Double(1 + explicitLineBreaks)
            }
            var total = beforePt + afterPt + lines * lineHeight
            if hasVisual || pXML.contains("<m:oMath") {
                total = max(total, beforePt + afterPt + lineHeight + visualExtraHeightPt(in: pXML))
            }
            if pXML.contains("<w:keepNext") {
                total += 4.0
            }
            return total
        }

        func tableHeightPt(_ tblXML: String) -> Double {
            guard let trRegex = Self.trBlockRegex,
                  let tcRegex = Self.tcBlockRegex,
                  let pRegex = Self.pBlockRegex else {
                return defaultLineHeightPt * 3.0
            }
            var totalTableHeight = 6.0
            let nsTbl = tblXML as NSString
            let rows = trRegex.matches(in: tblXML, range: NSRange(location: 0, length: nsTbl.length))
            for rowMatch in rows {
                let rowXML = nsTbl.substring(with: rowMatch.range)
                let nsRow = rowXML as NSString
                let cells = tcRegex.matches(in: rowXML, range: NSRange(location: 0, length: nsRow.length))
                let colCount = max(1, cells.count)
                var maxCellHeight = defaultLineHeightPt + 6.0
                for cellMatch in cells {
                    let cellXML = nsRow.substring(with: cellMatch.range)
                    let nsCell = cellXML as NSString
                    let cellWidthPt: Double
                    if let tcWMatch = cellXML.range(of: #"<w:tcW\b[^>]*\bw:w="\d+""#, options: .regularExpression) {
                        let tag = String(cellXML[tcWMatch])
                        cellWidthPt = max(60.0, Double(intAttribute("w:w", in: tag) ?? 2000) / 20.0)
                    } else {
                        cellWidthPt = contentWidthPt / Double(colCount)
                    }
                    var cellHeight = 4.0
                    for pMatch in pRegex.matches(in: cellXML, range: NSRange(location: 0, length: nsCell.length)) {
                        cellHeight += paragraphHeightPt(nsCell.substring(with: pMatch.range), availableWidthPt: cellWidthPt - 8.0)
                    }
                    maxCellHeight = max(maxCellHeight, cellHeight)
                }
                totalTableHeight += maxCellHeight
            }
            return totalTableHeight
        }

        var accumulatedPt = 0.0
        for block in topLevelXMLBlocks(in: xml) {
            if block.hasPrefix("<w:tbl") {
                accumulatedPt += tableHeightPt(block)
            } else if block.hasPrefix("<w:p") {
                accumulatedPt += paragraphHeightPt(block, availableWidthPt: contentWidthPt)
            }
        }
        return max(1, Int(ceil(accumulatedPt / contentHeightPt)))
    }

    private static func replaceExamCode(in text: String, code: Int) -> String {
        guard let regex = Self.examCodeRegex else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "Mã đề \(code)")
    }

    private static func sectionEnd(in xml: String, startingAt start: String.Index) -> String.Index? {
        guard let close = xml.range(of: "</w:sectPr>", range: start..<xml.endIndex) else { return nil }
        return close.upperBound
    }

    private static func stringAttribute(_ name: String, in tag: String) -> String? {
        guard let attrRange = tag.range(of: "\(name)=\"") else { return nil }
        if attrRange.lowerBound > tag.startIndex {
            let prev = tag[tag.index(before: attrRange.lowerBound)]
            if prev.isLetter || prev.isNumber || prev == "_" || prev == ":" || prev == "-" {
                return nil
            }
        }
        guard let endQuote = tag[attrRange.upperBound...].firstIndex(of: "\"") else { return nil }
        return String(tag[attrRange.upperBound..<endQuote])
    }

    private static func footerRelationships(in relationships: String) -> [(id: String, target: String)] {
        guard let tagRegex = Self.footerRelTagRegex else { return [] }
        let matches = tagRegex.matches(in: relationships, range: NSRange(relationships.startIndex..<relationships.endIndex, in: relationships))
        return matches.compactMap { match in
            guard let tagRange = Range(match.range, in: relationships) else { return nil }
            let tag = String(relationships[tagRange])
            guard let id = stringAttribute("Id", in: tag), let target = stringAttribute("Target", in: tag) else { return nil }
            return (id, target)
        }
    }

    private static func preferredFooterRelationship(in footers: [(id: String, target: String)], sectionXML: String) -> (id: String, target: String)? {
        if let defaultRefRegex = Self.footerDefaultRefRegex,
           let match = defaultRefRegex.firstMatch(in: sectionXML, range: NSRange(sectionXML.startIndex..<sectionXML.endIndex, in: sectionXML)),
           let idRange = Range(match.range(at: 1), in: sectionXML) {
            let defaultID = String(sectionXML[idRange])
            if let found = footers.first(where: { $0.id == defaultID }) {
                return found
            }
        }
        return footers.first
    }

    private static func maxRelationshipNumber(in xml: String) -> Int {
        guard let regex = Self.maxRelIdRegex else { return 0 }
        let range = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        return regex.matches(in: xml, range: range).compactMap { match in
            guard let numberRange = Range(match.range(at: 1), in: xml) else { return nil }
            return Int(xml[numberRange])
        }.max() ?? 0
    }

    private static func addFooterContentTypes(to url: URL, fileNames: [String]) throws {
        var xml = try String(contentsOf: url, encoding: .utf8)
        let overrides = fileNames.map { "<Override PartName=\"/word/\(escape($0))\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml\"/>" }.joined()
        xml = xml.replacingOccurrences(of: "</Types>", with: overrides + "</Types>")
        try Data(xml.utf8).write(to: url, options: .atomic)
    }

    private static func addHeaderContentTypes(to url: URL, fileNames: [String]) throws {
        var xml = try String(contentsOf: url, encoding: .utf8)
        let overrides = fileNames.map { "<Override PartName=\"/word/\(escape($0))\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml\"/>" }.joined()
        xml = xml.replacingOccurrences(of: "</Types>", with: overrides + "</Types>")
        try Data(xml.utf8).write(to: url, options: .atomic)
    }

    private static func removeFooterContentType(from url: URL, fileName: String) throws {
        var xml = try String(contentsOf: url, encoding: .utf8)
        let partName = "/word/\(escape(fileName))"
        let pattern = "<Override\\b(?=[^>]*PartName=\"\(NSRegularExpression.escapedPattern(for: partName))\")[^>]*/>"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            xml = regex.stringByReplacingMatches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml), withTemplate: "")
        }
        try Data(xml.utf8).write(to: url, options: .atomic)
    }

    private static func removingRelationship(id: String, from xml: String) -> String {
        let pattern = "<Relationship\\b(?=[^>]*\\bId=\"\(NSRegularExpression.escapedPattern(for: id))\")[^>]*/>"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return xml }
        return regex.stringByReplacingMatches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml), withTemplate: "")
    }

    private static func disableUpdateFieldsPrompt(in url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        var xml = try String(contentsOf: url, encoding: .utf8)
        if let regex = Self.updateFieldsTagRegex {
            xml = regex.stringByReplacingMatches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml), withTemplate: "")
        }
        try Data(xml.utf8).write(to: url, options: .atomic)
    }

    private static func adjustedSectionProperties(
        _ original: String,
        footerID: String,
        headerID: String? = nil,
        startsAtOne: Bool,
        nextPage: Bool = false,
        profile: DocxLayoutProfile,
        fitMode: DocxPageFitMode
    ) -> String {
        var sectPrAttrs = ""
        if let sectOpenMatch = original.range(of: #"<w:sectPr\b([^>]*)>"#, options: .regularExpression) {
            let openTag = String(original[sectOpenMatch])
            if let attrRange = openTag.range(of: #"(?<=<w:sectPr)\s*[^>]*?(?=>)"#, options: .regularExpression) {
                sectPrAttrs = String(openTag[attrRange]).trimmingCharacters(in: .whitespaces)
            }
        }
        let sectOpen = sectPrAttrs.isEmpty ? "<w:sectPr>" : "<w:sectPr \(sectPrAttrs)>"

        var headerRefs: [String] = []
        if let existingHeaderRegex = Self.headerRefTagRegex {
            let existing = existingHeaderRegex.matches(in: original, range: NSRange(original.startIndex..<original.endIndex, in: original)).compactMap { m -> String? in
                guard let r = Range(m.range, in: original) else { return nil }
                return String(original[r])
            }
            headerRefs.append(contentsOf: existing)
        }
        if let headerID, !headerRefs.contains(where: { $0.contains("w:type=\"first\"") }) {
            headerRefs.append("<w:headerReference w:type=\"first\" r:id=\"\(headerID)\"/>")
        }
        var footerRefs: [String] = [
            "<w:footerReference w:type=\"first\" r:id=\"\(footerID)\"/>",
            "<w:footerReference w:type=\"default\" r:id=\"\(footerID)\"/>"
        ]
        if original.contains("w:type=\"even\"") {
            footerRefs.append("<w:footerReference w:type=\"even\" r:id=\"\(footerID)\"/>")
        }

        var typeTag = ""
        if nextPage {
            typeTag = "<w:type w:val=\"nextPage\"/>"
        } else if let typeMatch = original.range(of: #"<w:type\b[^>]*/>"#, options: .regularExpression) {
            typeTag = String(original[typeMatch])
        }

        var pgSzTag = "<w:pgSz w:w=\"11906\" w:h=\"16838\"/>"
        if fitMode == .preserveTemplate,
           let pgSzMatch = original.range(of: #"<w:pgSz\b[^>]*/>"#, options: .regularExpression) {
            pgSzTag = String(original[pgSzMatch])
        }

        let profileMarginTag = "<w:pgMar w:top=\"\(profile.marginTopTwips)\" w:right=\"\(profile.marginRightTwips)\" w:bottom=\"\(profile.marginBottomTwips)\" w:left=\"\(profile.marginLeftTwips)\" w:header=\"\(profile.headerTwips)\" w:footer=\"\(profile.footerTwips)\" w:gutter=\"0\"/>"
        var pgMarTag = profileMarginTag
        if let pgMarMatch = original.range(of: #"<w:pgMar\b[^>]*/>"#, options: .regularExpression) {
            let existingMar = String(original[pgMarMatch])
            if fitMode == .preserveTemplate {
                pgMarTag = existingMar
            } else if !profile.overrideMargins {
                let top = intAttribute("w:top", in: existingMar) ?? profile.marginTopTwips
                let bottom = intAttribute("w:bottom", in: existingMar) ?? profile.marginBottomTwips
                let left = intAttribute("w:left", in: existingMar) ?? profile.marginLeftTwips
                let right = intAttribute("w:right", in: existingMar) ?? profile.marginRightTwips
                let gutter = intAttribute("w:gutter", in: existingMar) ?? 0
                if (680...1134).contains(top),
                   (680...1134).contains(bottom),
                   (794...1134).contains(left),
                   (794...1134).contains(right),
                   gutter == 0 {
                    pgMarTag = existingMar
                }
            }
        }

        var pgBordersTag = ""
        if let pgBordersRegex = Self.pgBordersBlockRegex,
           let pgBordersMatch = pgBordersRegex.firstMatch(in: original, range: NSRange(original.startIndex..<original.endIndex, in: original)),
           let pgBordersRange = Range(pgBordersMatch.range, in: original) {
            pgBordersTag = String(original[pgBordersRange])
        }

        var pgNumTypeTag = ""
        if startsAtOne {
            pgNumTypeTag = "<w:pgNumType w:fmt=\"decimal\" w:start=\"1\"/>"
        } else if let pgNumMatch = original.range(of: #"<w:pgNumType\b[^>]*/>"#, options: .regularExpression) {
            pgNumTypeTag = String(original[pgNumMatch])
        }

        var colsTag = "<w:cols w:space=\"708\"/>"
        if let colsMatch = original.range(of: #"<w:cols\b[^>]*/>"#, options: .regularExpression) {
            colsTag = String(original[colsMatch])
        }

        var titlePgTag = ""
        if headerID != nil || original.contains("<w:titlePg") {
            titlePgTag = "<w:titlePg/>"
        }

        var docGridTag = "<w:docGrid w:linePitch=\"360\"/>"
        if let docGridMatch = original.range(of: #"<w:docGrid\b[^>]*/>"#, options: .regularExpression) {
            docGridTag = String(original[docGridMatch])
        }

        var elements: [String] = []
        elements.append(contentsOf: headerRefs)
        elements.append(contentsOf: footerRefs)
        if !typeTag.isEmpty { elements.append(typeTag) }
        elements.append(pgSzTag)
        elements.append(pgMarTag)
        if !pgBordersTag.isEmpty { elements.append(pgBordersTag) }
        if !pgNumTypeTag.isEmpty { elements.append(pgNumTypeTag) }
        elements.append(colsTag)
        if !titlePgTag.isEmpty { elements.append(titlePgTag) }
        elements.append(docGridTag)

        return "\(sectOpen)\(elements.joined())</w:sectPr>"
    }

    private static func sectionBreak(
        from original: String,
        footerID: String,
        headerID: String?,
        profile: DocxLayoutProfile = .preserveTemplate,
        fitMode: DocxPageFitMode = .preserveTemplate
    ) -> String {
        let properties = adjustedSectionProperties(
            original,
            footerID: footerID,
            headerID: headerID,
            startsAtOne: true,
            nextPage: true,
            profile: profile,
            fitMode: fitMode
        )
        return "<w:p><w:pPr>\(properties)</w:pPr></w:p>"
    }

    private static func detectDocumentPageCount(in dir: URL, documentXML: String = "", footerXML: String = "") -> Int {
        let appURL = dir.appendingPathComponent("docProps/app.xml")
        if let appXML = try? String(contentsOf: appURL, encoding: .utf8),
           let regex = Self.appPagesRegex,
           let match = regex.firstMatch(in: appXML, range: NSRange(appXML.startIndex..<appXML.endIndex, in: appXML)),
           let range = Range(match.range(at: 1), in: appXML),
           let pages = Int(appXML[range]), pages > 0 {
            return pages
        }
        let headSlice = String(documentXML.prefix(12_000))
        let bodyPlain = visibleText(in: headSlice)
        if let regex = Self.deThiPagesRegex,
           let match = regex.firstMatch(in: bodyPlain, range: NSRange(bodyPlain.startIndex..<bodyPlain.endIndex, in: bodyPlain)),
           let matchedRange = Range(match.range, in: bodyPlain) {
            let digits = bodyPlain[matchedRange].filter(\.isNumber)
            if let pages = Int(digits), pages > 0 {
                return pages
            }
        }
        if let regex = Self.fldSimplePagesRegex,
           let match = regex.firstMatch(in: footerXML, range: NSRange(footerXML.startIndex..<footerXML.endIndex, in: footerXML)),
           let range = Range(match.range(at: 1), in: footerXML),
           let pages = Int(footerXML[range]), pages > 0 {
            return pages
        }
        return 4
    }

    private static func updateAppXmlPages(in url: URL, pageCount: Int) {
        guard FileManager.default.fileExists(atPath: url.path),
              var xml = try? String(contentsOf: url, encoding: .utf8) else { return }
        if let regex = Self.appPagesRegex {
            xml = regex.stringByReplacingMatches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml), withTemplate: "<Pages>\(pageCount)</Pages>")
            try? Data(xml.utf8).write(to: url, options: .atomic)
        }
    }

    /// Ensures the page-count line "(Đề thi có N trang)" uses the detected page count.
    private static func ensureBodyExamPageCount(in xml: String, pageCount: Int = 4, fontHalfPoints: Int = 24) -> String {
        let halfPts = max(24, fontHalfPoints)
        let pageCountRun = "<w:r><w:rPr><w:i/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>(Đề thi có \(pageCount) trang)</w:t></w:r>"

        if let marker = xml.range(of: "(Đề thi có") {
            let prefixRange = NSRange(xml.startIndex..<marker.lowerBound, in: xml)
            if let runRegex = Self.runOpenRegex,
               let lastRun = runRegex.matches(in: xml, range: prefixRange).last,
               let runTagRange = Range(lastRun.range, in: xml) {
                let afterMarker = marker.lowerBound..<xml.endIndex
                if let trangRange = xml.range(of: "trang)", range: afterMarker),
                   let runEnd = xml.range(of: "</w:r>", range: trangRange.upperBound..<xml.endIndex) {
                    var result = xml
                    result.replaceSubrange(runTagRange.lowerBound..<runEnd.upperBound, with: pageCountRun)
                    return result
                } else if let paragraphEnd = xml.range(of: "</w:p>", range: marker.upperBound..<xml.endIndex) {
                    var result = xml
                    result.replaceSubrange(runTagRange.lowerBound..<paragraphEnd.lowerBound, with: pageCountRun)
                    return result
                }
            }
        }

        // Only insert after a separator dash line inside the leading header table, never inside question bodies.
        if let firstTableRegex = Self.firstTableRegex,
           let firstTableMatch = firstTableRegex.firstMatch(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)),
           let tableRange = Range(firstTableMatch.range, in: xml) {
            let tableXML = String(xml[tableRange])
            let tableText = visibleText(in: tableXML).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            if tableText.contains("nam hoc") || tableText.contains("truong") || tableText.contains("de kiem tra") {
                if let runRegex = Self.runBlockRegex,
                   let dashTextRegex = Self.dashTextOnlyRegex {
                    let nsTable = tableXML as NSString
                    for match in runRegex.matches(in: tableXML, range: NSRange(location: 0, length: nsTable.length)) {
                        let runXML = nsTable.substring(with: match.range)
                        let nsRun = runXML as NSString
                        if dashTextRegex.firstMatch(in: runXML, range: NSRange(location: 0, length: nsRun.length)) != nil,
                           let dashRange = Range(match.range, in: tableXML) {
                            var updatedTable = tableXML
                            let insertion = "<w:r><w:br/></w:r>" + pageCountRun
                            updatedTable.insert(contentsOf: insertion, at: dashRange.upperBound)
                            var result = xml
                            result.replaceSubrange(tableRange, with: updatedTable)
                            return result
                        }
                    }
                }
            }
        }

        return xml
    }

    private static func blankFirstPageHeader() -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:hdr xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:p/></w:hdr>"
    }

    private static func replacingPageFooter(in footer: String, code: Int, rightTabPosition: Int, pageCount: Int = 4, fontHalfPoints: Int = 24) -> String {
        let folded = footer.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard folded.contains("ma de"), (folded.contains("instrtext") || folded.contains("fldsimple")), folded.contains("page") else {
            return generatedFooter(code: code, rightTabPosition: rightTabPosition, pageCount: pageCount, fontHalfPoints: fontHalfPoints)
        }
        var withCode = replaceExamCode(in: footer, code: code)
        withCode = withCode.replacingOccurrences(of: "NUMPAGES", with: "SECTIONPAGES")
        if let fldSimpleRegex = Self.fldSimpleSectionReplaceRegex {
            withCode = fldSimpleRegex.stringByReplacingMatches(in: withCode, range: NSRange(withCode.startIndex..<withCode.endIndex, in: withCode), withTemplate: "$1\(pageCount)$3")
        }
        return movingRightTab(in: withCode, to: rightTabPosition)
    }

    private static func rightTextMargin(in section: String) -> Int {
        func tag(_ pattern: String) -> String? {
            guard let match = section.range(of: pattern, options: .regularExpression) else { return nil }
            return String(section[match])
        }
        let pageSize = tag("<w:pgSz\\b[^>]*/>")
        let pageMargins = tag("<w:pgMar\\b[^>]*/>")
        let width = pageSize.flatMap { intAttribute("w:w", in: $0) } ?? 11906
        let left = pageMargins.flatMap { intAttribute("w:left", in: $0) } ?? 1020
        let right = pageMargins.flatMap { intAttribute("w:right", in: $0) } ?? 1020
        let gutter = pageMargins.flatMap { intAttribute("w:gutter", in: $0) } ?? 0
        return max(1000, width - left - right - gutter)
    }

    private static func movingRightTab(in footer: String, to position: Int) -> String {
        guard let regex = Self.rightTabRegex,
              let positionRegex = Self.tabPosAttrRegex else { return footer }
        let matches = regex.matches(in: footer, range: NSRange(footer.startIndex..<footer.endIndex, in: footer)).reversed()
        var result = footer
        for match in matches {
            guard let range = Range(match.range, in: result) else { continue }
            var tab = String(result[range])
            if positionRegex.firstMatch(in: tab, range: NSRange(tab.startIndex..<tab.endIndex, in: tab)) != nil {
                tab = positionRegex.stringByReplacingMatches(in: tab, range: NSRange(tab.startIndex..<tab.endIndex, in: tab), withTemplate: "w:pos=\"\(position)\"")
            } else if let close = tab.range(of: "/>"), !tab.contains("w:pos=") {
                tab.insert(contentsOf: " w:pos=\"\(position)\"", at: close.lowerBound)
            }
            result.replaceSubrange(range, with: tab)
        }
        return result
    }

    private static func replacingHeaderFields(in xml: String, info: ExamExportInfo, code: Int) -> String {
        guard let regex = Self.tTagWithAttrsCaptureRegex else {
            return resizeStudentInfoTable(in: replaceExamCode(in: xml, code: code))
        }
        // Header metadata and exam code live in the leading portion of the document body.
        let headerCutoff = xml.range(of: "PHẦN I", options: .caseInsensitive)?.lowerBound
            ?? xml.index(xml.startIndex, offsetBy: min(16_000, xml.count))
        let headerSlice = String(xml[..<headerCutoff])
        let tailSlice = String(xml[headerCutoff...])

        let nsRange = NSRange(headerSlice.startIndex..<headerSlice.endIndex, in: headerSlice)
        var result = headerSlice
        for match in regex.matches(in: headerSlice, range: nsRange).reversed() {
            guard let valueRange = Range(match.range(at: 2), in: result) else { continue }
            let raw = String(result[valueRange])
            let decoded = unescapeXML(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            var replacement: String?
            let normalized = decoded.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .replacingOccurrences(of: "đ", with: "d")
            if normalized.hasPrefix("truong"), !info.school.isEmpty {
                replacement = info.school
            } else if normalized.hasPrefix("to "), !info.group.isEmpty {
                replacement = info.group
            } else if normalized.hasPrefix("nam hoc"), !info.academicYear.isEmpty {
                replacement = "NĂM HỌC \(info.academicYear)"
            } else if normalized.range(of: #"^mon(?:\s*(?:hoc|thi))?\s*:"#, options: .regularExpression) != nil, !info.subject.isEmpty {
                let subjectHasGrade = !info.grade.isEmpty && info.subject.range(of: "\\b\(NSRegularExpression.escapedPattern(for: info.grade))\\s*$", options: [.regularExpression, .caseInsensitive]) != nil
                let grade = info.grade.isEmpty || subjectHasGrade ? "" : " \(info.grade)"
                replacement = "MÔN: \(info.subject)\(grade)"
            } else if normalized.range(of: #"^thoi gian(?:\s+lam bai)?\s*:"#, options: .regularExpression) != nil, !info.durationMinutes.isEmpty {
                replacement = replacingDuration(in: decoded, minutes: info.durationMinutes)
                    .replacingOccurrences(of: "PHÚT", with: "phút")
                    .replacingOccurrences(of: "Phút", with: "phút")
            } else if normalized.hasPrefix("de kiem tra"), !info.title.isEmpty {
                replacement = info.title
            } else if normalized.hasPrefix("so bao danh") {
                replacement = abbreviatingStudentNumberLabel(in: decoded)
            } else if normalized.range(of: #"^ma de\b.*\d"#, options: .regularExpression) != nil {
                replacement = "Mã đề \(code)"
            }
            if let replacement, let updatedRange = Range(match.range(at: 2), in: result) {
                result.replaceSubrange(updatedRange, with: escape(replacement))
            }
        }
        let updatedHeader = replaceExamCode(in: result, code: code)
        return resizeStudentInfoTable(in: updatedHeader + tailSlice)
    }

    private static func abbreviatingStudentNumberLabel(in text: String) -> String {
        guard let regex = Self.sbdRegex else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text), withTemplate: "SBD")
    }

    /// Gives the student-number cell enough room to keep its label and dots on one line.
    private static func resizeStudentInfoTable(in xml: String) -> String {
        guard let tableRegex = Self.firstTableRegex,
              let gridColRegex = Self.gridColRegex,
              let widthRegex = Self.widthAttrRegex,
              let rowRegex = Self.trBlockRegex else { return xml }
        let headerScanLimit = xml.index(xml.startIndex, offsetBy: min(24_000, xml.count))
        let scanSlice = String(xml[..<headerScanLimit])
        var result = xml
        let tables = tableRegex.matches(in: scanSlice, range: NSRange(scanSlice.startIndex..<scanSlice.endIndex, in: scanSlice)).reversed()
        for match in tables {
            guard let tableRange = Range(match.range, in: result) else { continue }
            var table = String(result[tableRange])
            let tableText = visibleText(in: table).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            guard tableText.contains("so bao danh") || tableText.contains("sbd"),
                  let gridRange = table.range(of: "<w:tblGrid>"),
                  let gridEnd = table.range(of: "</w:tblGrid>", range: gridRange.lowerBound..<table.endIndex) else { continue }
            let gridContentsRange = gridRange.upperBound..<gridEnd.lowerBound
            let gridContents = String(table[gridContentsRange])
            let gridMatches = gridColRegex.matches(in: gridContents, range: NSRange(gridContents.startIndex..<gridContents.endIndex, in: gridContents))
            guard gridMatches.count >= 3 else { continue }
            var oldWidths: [Int] = []
            for gridMatch in gridMatches.prefix(3) {
                guard let tagRange = Range(gridMatch.range, in: gridContents) else { break }
                let tag = String(gridContents[tagRange])
                guard let widthMatch = widthRegex.firstMatch(in: tag, range: NSRange(tag.startIndex..<tag.endIndex, in: tag)),
                      let valueRange = Range(widthMatch.range(at: 1), in: tag),
                      let value = Int(tag[valueRange]) else { break }
                oldWidths.append(value)
            }
            guard oldWidths.count == 3 else { continue }
            let total = oldWidths.reduce(0, +)
            let firstWidth = Int((Double(total) * 0.42).rounded())
            let secondWidth = Int((Double(total) * 0.33).rounded())
            let newWidths = [firstWidth, secondWidth, total - firstWidth - secondWidth]

            func updatingTags(_ source: String, regex: NSRegularExpression, widths: [Int]) -> String {
                var output = source
                let matches = regex.matches(in: source, range: NSRange(source.startIndex..<source.endIndex, in: source)).prefix(widths.count).enumerated().reversed()
                for (index, match) in matches {
                    guard let range = Range(match.range, in: output) else { continue }
                    let tag = String(output[range])
                    let updatedTag = widthRegex.stringByReplacingMatches(in: tag, range: NSRange(tag.startIndex..<tag.endIndex, in: tag), withTemplate: "w:w=\"\(widths[index])\"")
                    output.replaceSubrange(range, with: updatedTag)
                }
                return output
            }

            let updatedGrid = updatingTags(gridContents, regex: gridColRegex, widths: newWidths)
            table.replaceSubrange(gridContentsRange, with: updatedGrid)
            guard let studentRowMatch = rowRegex.matches(in: table, range: NSRange(table.startIndex..<table.endIndex, in: table)).first(where: { rowMatch in
                guard let range = Range(rowMatch.range, in: table) else { return false }
                return visibleText(in: String(table[range])).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains("so bao danh")
            }), let studentRowRange = Range(studentRowMatch.range, in: table),
                  let tcWRegex = try? NSRegularExpression(pattern: "<w:tcW\\b[^>]*/>") else { continue }
            let studentRow = String(table[studentRowRange])
            let adjustedRow = lengtheningStudentNumberDots(in: updatingTags(studentRow, regex: tcWRegex, widths: newWidths))
            table.replaceSubrange(studentRowRange, with: adjustedRow)
            result.replaceSubrange(tableRange, with: table)
        }
        return result
    }

    private static func lengtheningStudentNumberDots(in row: String) -> String {
        guard let cellRegex = Self.tcBlockRegex,
              let textRegex = Self.tTagFullRegex,
              let dotsRegex = Self.dotsShortRegex else { return row }
        var result = row
        let cells = cellRegex.matches(in: row, range: NSRange(row.startIndex..<row.endIndex, in: row)).reversed()
        for cellMatch in cells {
            guard let cellRange = Range(cellMatch.range, in: result) else { continue }
            var cell = String(result[cellRange])
            guard visibleText(in: cell).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains("sbd") else { continue }
            let textNodes = textRegex.matches(in: cell, range: NSRange(cell.startIndex..<cell.endIndex, in: cell)).reversed()
            for textNode in textNodes {
                guard let textRange = Range(textNode.range, in: cell) else { continue }
                var node = String(cell[textRange])
                let matches = dotsRegex.matches(in: node, range: NSRange(node.startIndex..<node.endIndex, in: node)).reversed()
                for match in matches where match.range.length < 16 {
                    guard let dotsRange = Range(match.range, in: node) else { continue }
                    node.replaceSubrange(dotsRange, with: String(repeating: ".", count: 16))
                }
                cell.replaceSubrange(textRange, with: node)
            }
            result.replaceSubrange(cellRange, with: cell)
        }
        return result
    }

    struct TemplateQuestion {
        var sourceNumber: Int
        var blocks: [String]
    }

    struct TemplatePart {
        var name: String
        var leadingBlocks: [String] = []
        var questions: [TemplateQuestion] = []
    }

    struct TemplateBody {
        var leadingBlocks: [String] = []
        var parts: [TemplatePart] = []
    }

    static func renderTemplateBody(
        _ body: String,
        variant: MixedVariant?,
        info: ExamExportInfo,
        code: Int,
        pageCount: Int = 4,
        profile: DocxLayoutProfile = .preserveTemplate,
        sectionXML: String? = nil,
        preparsedTemplate: TemplateBody? = nil
    ) -> String {
        let halfPts = max(24, profile.fontHalfPoints)
        let stripManualBreaks = info.pageFitMode == .fit4A4Pages || profile.forceUniformFontSize
        let printableWidth = sectionXML.map { rightTextMargin(in: $0) } ?? (11906 - profile.marginLeftTwips - profile.marginRightTwips)

        guard let variant else {
            return appendingEndMarker(
                to: resizeStudentInfoTable(
                    in: normalizeTypography(
                        in: cleanExamFormatting(
                            in: ensureExamHeader(in: replacingHeaderFields(in: body, info: info, code: code), info: info, code: code, pageCount: pageCount, fontHalfPoints: halfPts),
                            pageCount: pageCount,
                            stripUnderlines: false,
                            stripManualPageBreaks: stripManualBreaks
                        ),
                        profile: profile
                    )
                ),
                fontHalfPoints: halfPts
            )
        }
        let template = preparsedTemplate ?? parseTemplateBody(body)
        guard template.parts.contains(where: { !$0.questions.isEmpty }) else {
            return appendingEndMarker(
                to: resizeStudentInfoTable(
                    in: normalizeTypography(
                        in: cleanExamFormatting(
                            in: ensureExamHeader(in: replacingHeaderFields(in: body, info: info, code: code), info: info, code: code, pageCount: pageCount, fontHalfPoints: halfPts),
                            pageCount: pageCount,
                            stripUnderlines: false,
                            stripManualPageBreaks: stripManualBreaks
                        ),
                        profile: profile
                    )
                ),
                fontHalfPoints: halfPts
            )
        }

        let variantPartOrder = uniquePreservingOrder(variant.questions.map(\.part))
        let orderedParts = variantPartOrder.compactMap { name in template.parts.first(where: { samePart($0.name, name) }) }
            + template.parts.filter { part in !variantPartOrder.contains(where: { samePart($0, part.name) }) }
        var chunks: [String]
        if stripManualBreaks {
            var trimmedLeading = template.leadingBlocks
            while let last = trimmedLeading.last, isPureBlankParagraph(last) {
                trimmedLeading.removeLast()
            }
            chunks = trimmedLeading
        } else {
            chunks = template.leadingBlocks
        }

        for (partIndex, part) in orderedParts.enumerated() {
            if stripManualBreaks {
                let cleanedHeaders = cleanPartLeadingBlocks(part.leadingBlocks, isFirstPart: partIndex == 0, profile: profile)
                chunks.append(contentsOf: cleanedHeaders)
            } else {
                chunks.append(contentsOf: part.leadingBlocks)
            }
            let mapped = variant.questions.filter { samePart($0.part, part.name) }
            let selectedQuestions = mapped.isEmpty ? part.questions.map { MixedQuestion(sourceNumber: $0.sourceNumber, number: $0.sourceNumber, part: part.name, type: .multipleChoice, stem: "", options: [], assertions: [], answerText: "") } : mapped
            for mixedQuestion in selectedQuestions {
                let source: TemplateQuestion?
                if mixedQuestion.sourceOrderInPart >= 0,
                   part.questions.indices.contains(mixedQuestion.sourceOrderInPart) {
                    source = part.questions[mixedQuestion.sourceOrderInPart]
                } else {
                    source = part.questions.first(where: { $0.sourceNumber == mixedQuestion.sourceNumber })
                        ?? (part.questions.indices.contains(mixedQuestion.sourceNumber - 1) ? part.questions[mixedQuestion.sourceNumber - 1] : nil)
                }

                if mixedQuestion.hasContentEdits {
                    if !mixedQuestion.hasStemEdits, let source {
                        chunks.append(contentsOf: renderEditedOptionsWithSourceStem(source, mixed: mixedQuestion, profile: profile, printableWidth: printableWidth))
                    } else {
                        chunks.append(contentsOf: renderPlainMixedQuestion(mixedQuestion, profile: profile, printableWidth: printableWidth))
                    }
                    continue
                }

                if let source {
                    chunks.append(contentsOf: renderQuestion(source, mixed: mixedQuestion, profile: profile, printableWidth: printableWidth))
                } else {
                    chunks.append(contentsOf: renderPlainMixedQuestion(mixedQuestion, profile: profile, printableWidth: printableWidth))
                }
            }
        }
        let xml = removingTrailingPageBreakParagraphs(in: chunks.joined())
        return appendingEndMarker(
            to: resizeStudentInfoTable(
                in: normalizeTypography(
                    in: cleanExamFormatting(
                        in: ensureExamHeader(in: replacingHeaderFields(in: xml, info: info, code: code), info: info, code: code, pageCount: pageCount, fontHalfPoints: halfPts),
                        pageCount: pageCount,
                        stripUnderlines: false,
                        stripManualPageBreaks: stripManualBreaks
                    ),
                    profile: profile
                )
            ),
            fontHalfPoints: halfPts
        )
    }

    private static func isPureBlankParagraph(_ block: String) -> Bool {
        guard block.hasPrefix("<w:p"), !block.hasPrefix("<w:pPr") else { return false }
        let hasVisible = !visibleText(in: block).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasVisual = block.contains("<w:drawing") || block.contains("<m:oMath") || block.contains("<w:pict") || block.contains("<w:object")
        return !hasVisible && !hasVisual
    }

    private static func cleanPartLeadingBlocks(_ blocks: [String], isFirstPart: Bool, profile: DocxLayoutProfile) -> [String] {
        var filtered = blocks.filter { !isPureBlankParagraph($0) }
        guard !filtered.isEmpty else { return [] }
        for idx in filtered.indices {
            guard filtered[idx].hasPrefix("<w:p"), !filtered[idx].hasPrefix("<w:pPr") else { continue }
            filtered[idx] = cleanPartHeaderParagraph(
                filtered[idx],
                beforeTwips: (idx == 0 && !isFirstPart) ? profile.partHeaderBeforeTwips : max(20, profile.partHeaderBeforeTwips / 2),
                afterTwips: idx == filtered.count - 1 ? profile.partHeaderAfterTwips : 20,
                lineSpacing240: max(240, profile.lineSpacing240)
            )
        }
        return filtered
    }

    private static func cleanPartHeaderParagraph(_ xml: String, beforeTwips: Int, afterTwips: Int, lineSpacing240: Int) -> String {
        var result = xml
        if let spacingRegex = Self.spacingTagRegex {
            result = spacingRegex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: (result as NSString).length), withTemplate: "")
        }
        if let tabsRegex = Self.tabsBlockRegex {
            result = tabsRegex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: (result as NSString).length), withTemplate: "")
        }
        if let keepRegex = Self.keepTagRegex {
            result = keepRegex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: (result as NSString).length), withTemplate: "")
        }
        // Attach part headings/instructions to the first following question with <w:keepNext/> so they never orphan.
        let spacingAndKeep = "<w:keepNext/><w:spacing w:before=\"\(beforeTwips)\" w:after=\"\(afterTwips)\" w:line=\"\(lineSpacing240)\" w:lineRule=\"auto\"/>"
        if let pPrRegex = Self.pPrBlockRegex,
           let match = pPrRegex.firstMatch(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result)),
           let range = Range(match.range, in: result),
           let closeTag = result.range(of: "</w:pPr>", range: range) {
            result.insert(contentsOf: spacingAndKeep, at: closeTag.lowerBound)
        } else if let selfCloseRegex = Self.pPrSelfCloseRegex,
                  let match = selfCloseRegex.firstMatch(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result)),
                  let range = Range(match.range, in: result) {
            result.replaceSubrange(range, with: "<w:pPr>\(spacingAndKeep)</w:pPr>")
        } else if let pOpenRegex = Self.safePOpenRegex,
                  let pOpenMatch = pOpenRegex.firstMatch(in: result, range: NSRange(location: 0, length: (result as NSString).length)),
                  let pOpen = Range(pOpenMatch.range, in: result) {
            result.insert(contentsOf: "<w:pPr>\(spacingAndKeep)</w:pPr>", at: pOpen.upperBound)
        }
        return result
    }

    private static func optionColumnLimits(printableWidth: Int, fontSizePt: Int) -> (quarterStep: Int, halfStep: Int, maxChars1Col: Int, maxChars2Col: Int) {
        let quarterStep = max(2100, (printableWidth - 400) / 4)
        let halfStep = max(4200, (printableWidth - 400) / 2)
        let fontPt = Double(max(12, fontSizePt))
        let approxCharPt = fontPt * 0.51
        let maxChars1Col = max(14, Int(floor(((Double(quarterStep) / 20.0) - 10.0) / approxCharPt)))
        let maxChars2Col = max(32, Int(floor(((Double(halfStep) / 20.0) - 12.0) / approxCharPt)))
        return (quarterStep, halfStep, maxChars1Col, maxChars2Col)
    }

    private static func renderEditedOptionsWithSourceStem(_ source: TemplateQuestion, mixed: MixedQuestion, profile: DocxLayoutProfile, printableWidth: Int) -> [String] {
        let blocks = source.blocks
        guard !blocks.isEmpty else {
            return renderPlainMixedQuestion(mixed, profile: profile, printableWidth: printableWidth)
        }
        let isTrueFalse = mixed.type == .trueFalse
        let firstOptionIndex = blocks.indices.dropFirst().firstIndex(where: {
            isOptionOrAssertionText(visibleText(in: blocks[$0]), allowDotAssertion: isTrueFalse)
        }) ?? blocks.count
        var stemBlocks = Array(blocks[..<firstOptionIndex])
        let splitFirst = splitStemIfContainsImage(stemBlocks[0])
        if splitFirst.count > 1 {
            stemBlocks[0] = replacingQuestionNumber(in: splitFirst[0], with: mixed.number, profile: profile)
            for (idx, extra) in splitFirst.dropFirst().enumerated() {
                stemBlocks.insert(cleanStemParagraph(extra, profile: profile), at: 1 + idx)
            }
        } else {
            stemBlocks[0] = replacingQuestionNumber(in: stemBlocks[0], with: mixed.number, profile: profile)
        }
        for i in 1..<stemBlocks.count {
            stemBlocks[i] = cleanStemParagraph(stemBlocks[i], profile: profile)
        }
        return stemBlocks + renderPlainOptionsBlocks(for: mixed, profile: profile, printableWidth: printableWidth)
    }

    private static func renderPlainOptionsBlocks(for mixed: MixedQuestion, profile: DocxLayoutProfile, printableWidth: Int) -> [String] {
        switch mixed.type {
        case .multipleChoice, .trueFalse:
            let halfPts = max(24, profile.fontHalfPoints)
            let lineSpacing = max(240, profile.lineSpacing240)
            let font = "<w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/>"
            let rPrNormal = "<w:rPr>\(font)<w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr>"
            let rPrBold = "<w:rPr>\(font)<w:b/><w:bCs/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr>"
            let isTrueFalse = mixed.type == .trueFalse
            let items = isTrueFalse ? mixed.assertions : mixed.options
            let tabRun = "<w:r>\(rPrNormal)<w:tab/></w:r>"
            let optionRuns = items.enumerated().map { idx, item -> String in
                let lbl = label(at: idx, trueFalse: isTrueFalse)
                let suffix = isTrueFalse ? ")" : "."
                let content = item.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "^[A-Za-z]\\s*[.):]\\s*", with: "", options: .regularExpression)
                return "<w:r>\(rPrBold)<w:t xml:space=\"preserve\">\(lbl)\(suffix) </w:t></w:r><w:r>\(rPrNormal)<w:t xml:space=\"preserve\">\(escape(content))</w:t></w:r>"
            }
            let maxLen = items.map { $0.count }.max() ?? 0
            let totalLen = items.reduce(0) { $0 + $1.count }
            let limits = optionColumnLimits(printableWidth: printableWidth, fontSizePt: profile.fontSizePt)
            let pPr1Line = "<w:pPr><w:tabs><w:tab w:val=\"left\" w:pos=\"360\"/><w:tab w:val=\"left\" w:pos=\"\(360 + limits.quarterStep)\"/><w:tab w:val=\"left\" w:pos=\"\(360 + 2 * limits.quarterStep)\"/><w:tab w:val=\"left\" w:pos=\"\(360 + 3 * limits.quarterStep)\"/></w:tabs><w:spacing w:before=\"\(profile.optionBeforeTwips)\" w:after=\"\(profile.optionAfterTwips)\" w:line=\"\(lineSpacing)\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/>\(rPrNormal)</w:pPr>"
            let pPr2Lines = "<w:pPr><w:tabs><w:tab w:val=\"left\" w:pos=\"360\"/><w:tab w:val=\"left\" w:pos=\"\(360 + limits.halfStep)\"/></w:tabs><w:spacing w:before=\"\(profile.optionBeforeTwips)\" w:after=\"\(profile.optionAfterTwips)\" w:line=\"\(lineSpacing)\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/>\(rPrNormal)</w:pPr>"
            let pPr4Lines = "<w:pPr><w:tabs><w:tab w:val=\"left\" w:pos=\"360\"/></w:tabs><w:spacing w:before=\"\(profile.optionBeforeTwips)\" w:after=\"\(profile.optionAfterTwips)\" w:line=\"\(lineSpacing)\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/>\(rPrNormal)</w:pPr>"

            if optionRuns.count == 4 && maxLen <= limits.maxChars1Col && totalLen <= limits.maxChars1Col * 4 - 4 {
                return ["<w:p>\(pPr1Line)\(tabRun)\(optionRuns[0])\(tabRun)\(optionRuns[1])\(tabRun)\(optionRuns[2])\(tabRun)\(optionRuns[3])</w:p>"]
            } else if optionRuns.count == 4 && maxLen <= limits.maxChars2Col {
                return [
                    "<w:p>\(pPr2Lines)\(tabRun)\(optionRuns[0])\(tabRun)\(optionRuns[1])</w:p>",
                    "<w:p>\(pPr2Lines)\(tabRun)\(optionRuns[2])\(tabRun)\(optionRuns[3])</w:p>"
                ]
            } else {
                return optionRuns.map { "<w:p>\(pPr4Lines)\(tabRun)\($0)</w:p>" }
            }
        case .shortAnswer, .essay:
            return []
        }
    }

    private static func renderPlainMixedQuestion(_ mixed: MixedQuestion, profile: DocxLayoutProfile = .preserveTemplate, printableWidth: Int = 9866) -> [String] {
        let halfPts = max(24, profile.fontHalfPoints)
        let lineSpacing = max(240, profile.lineSpacing240)
        let font = "<w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/>"
        let rPrNormal = "<w:rPr>\(font)<w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr>"
        let rPrBold = "<w:rPr>\(font)<w:b/><w:bCs/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr>"
        let stemPPr = "<w:pPr><w:spacing w:before=\"\(profile.stemBeforeTwips)\" w:after=\"\(profile.stemAfterTwips)\" w:line=\"\(lineSpacing)\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"both\"/></w:pPr>"

        let stemLines = mixed.stem.components(separatedBy: .newlines)
        var blocks: [String] = []
        let firstStemLine = stemLines.first ?? ""
        let labelRun = "<w:r>\(rPrBold)<w:t xml:space=\"preserve\">Câu \(mixed.number). </w:t></w:r>"
        let firstTextRun = "<w:r>\(rPrNormal)<w:t xml:space=\"preserve\">\(escape(firstStemLine))</w:t></w:r>"
        blocks.append("<w:p>\(stemPPr)\(labelRun)\(firstTextRun)</w:p>")
        for extra in stemLines.dropFirst() {
            let trimmed = extra.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                blocks.append("<w:p>\(stemPPr)<w:r>\(rPrNormal)<w:t xml:space=\"preserve\">\(escape(extra))</w:t></w:r></w:p>")
            }
        }
        blocks.append(contentsOf: renderPlainOptionsBlocks(for: mixed, profile: profile, printableWidth: printableWidth))
        return blocks
    }

    /// Some exam templates end with a manual page-break paragraph. Once variants
    /// are concatenated into independent sections, that trailing break creates
    /// a mostly blank extra page before the end marker for every exam code.
    private static func removingTrailingPageBreakParagraphs(in xml: String) -> String {
        guard let regex = Self.trailingPageBreakParagraphRegex else { return xml }
        var result = xml
        while true {
            let tailStart = result.count > 8_000 ? result.index(result.endIndex, offsetBy: -8_000) : result.startIndex
            let tail = String(result[tailStart...])
            guard let match = regex.firstMatch(in: tail, range: NSRange(tail.startIndex..<tail.endIndex, in: tail)),
                  let rangeInTail = Range(match.range, in: tail) else { break }
            let paragraph = String(tail[rangeInTail])
            guard visibleText(in: paragraph).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { break }
            let offset = tail.distance(from: tail.startIndex, to: rangeInTail.lowerBound)
            let removeStart = result.index(tailStart, offsetBy: offset)
            let removeEnd = result.index(removeStart, offsetBy: paragraph.count)
            result.removeSubrange(removeStart..<removeEnd)
        }
        return result
    }

    private static func appendingEndMarker(to xml: String, fontHalfPoints: Int = 24) -> String {
        let halfPts = max(24, fontHalfPoints)
        let tail = String(xml.suffix(2_500))
        let normalized = visibleText(in: tail).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("- het -") else { return xml }
        let marker = "<w:p><w:pPr><w:spacing w:before=\"40\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:b/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr><w:t xml:space=\"preserve\">- HẾT -</w:t></w:r></w:p>"
        return xml + marker
    }

    private static func stripAnswerFormatting(in xml: String) -> String {
        var result = xml
        if let underlineRegex = Self.underlineRegex, result.contains("<w:u") {
            result = underlineRegex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result), withTemplate: "")
        }
        if let yellowHighlightRegex = Self.yellowHighlightRegex, result.contains("yellow") {
            result = yellowHighlightRegex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result), withTemplate: "")
        }
        if let redColorRegex = Self.colorTagRegex, result.contains("<w:color") {
            let matches = redColorRegex.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result)).reversed()
            for match in matches {
                let valueRange = (Range(match.range(at: 1), in: result) ?? Range(match.range(at: 2), in: result))
                guard let fullRange = Range(match.range, in: result),
                      let valueRange else { continue }
                let colorValue = String(result[valueRange])
                if WordImportService.isReddishColor(colorValue) {
                    result.removeSubrange(fullRange)
                }
            }
        }
        return result
    }

    /// Removes answer-key highlight and dirty field flags, normalizes page-count text,
    /// and removes mid-body manual page breaks / lastRenderedPageBreak hints when fitting to A4 pages.
    private static func cleanExamFormatting(
        in xml: String,
        pageCount: Int = 4,
        stripUnderlines: Bool = false,
        stripManualPageBreaks: Bool = false
    ) -> String {
        var result = xml
        if stripUnderlines {
            result = stripAnswerFormatting(in: result)
        } else if result.contains("yellow"), let yellowHighlightRegex = Self.yellowHighlightRegex {
            result = yellowHighlightRegex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: (result as NSString).length), withTemplate: "")
        }
        if stripManualPageBreaks {
            if result.contains("w:type=\"page\"") || result.contains("w:type='page'") {
                result = removingManualPageBreaks(in: result)
            }
            if result.contains("<w:lastRenderedPageBreak/>") {
                result = result.replacingOccurrences(of: "<w:lastRenderedPageBreak/>", with: "")
            }
        }
        // Dirty fields make Word prompt before updating fields. Page-number
        // fields are recalculated by Word on their own, so keep the file quiet.
        if result.contains(" w:dirty=\"true\"") {
            result = result.replacingOccurrences(of: " w:dirty=\"true\"", with: "")
        }
        if result.contains("<w:fldChar") {
            result = simplifyingSectionPagesFields(in: result)
        }
        if (result.contains("(Đề thi có") || result.contains("Đề thi có")),
           let deThiRegex = Self.deThiPagesRegex {
            result = deThiRegex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: (result as NSString).length), withTemplate: "(Đề thi có \(pageCount) trang)")
        }
        return result
    }

    private static func removingManualPageBreaks(in xml: String) -> String {
        guard let brRegex = Self.pageBreakTagRegex else { return xml }
        let nsXML = xml as NSString
        let matches = brRegex.matches(in: xml, range: NSRange(location: 0, length: nsXML.length))
        guard !matches.isEmpty else { return xml }

        var removalRanges: [NSRange] = []
        for match in matches {
            let brRange = match.range
            let beforeRange = NSRange(location: 0, length: brRange.location)
            let pStart = nsXML.range(of: "<w:p", options: .backwards, range: beforeRange)
            let pEnd = nsXML.range(of: "</w:p>", options: [], range: NSRange(location: brRange.location + brRange.length, length: nsXML.length - (brRange.location + brRange.length)))
            if pStart.location != NSNotFound, pEnd.location != NSNotFound {
                let tagCharAfterP = pStart.location + 4 < nsXML.length ? nsXML.character(at: pStart.location + 4) : 0
                let isValidPOpen = (tagCharAfterP == 62 /* > */ || tagCharAfterP == 32 /* space */ || tagCharAfterP == 9 || tagCharAfterP == 10 || tagCharAfterP == 13)
                if isValidPOpen {
                    let fullPRange = NSRange(location: pStart.location, length: (pEnd.location + pEnd.length) - pStart.location)
                    let pXML = nsXML.substring(with: fullPRange)
                    let hasVisual = pXML.contains("<w:drawing") || pXML.contains("<m:oMath") || pXML.contains("<w:pict") || pXML.contains("<w:object") || pXML.contains("<w:sectPr")
                    let hasVisibleText = !visibleText(in: pXML).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    if !hasVisual && !hasVisibleText {
                        if removalRanges.last.map({ NSIntersectionRange($0, fullPRange).length > 0 }) != true {
                            removalRanges.append(fullPRange)
                        }
                        continue
                    }
                }
            }
            removalRanges.append(brRange)
        }

        let sorted = removalRanges.sorted { $0.location < $1.location }
        var chunks: [String] = []
        var cursor = 0
        for r in sorted {
            if r.location >= cursor {
                if r.location > cursor {
                    chunks.append(nsXML.substring(with: NSRange(location: cursor, length: r.location - cursor)))
                }
                cursor = r.location + r.length
            }
        }
        if cursor < nsXML.length {
            chunks.append(nsXML.substring(with: NSRange(location: cursor, length: nsXML.length - cursor)))
        }
        return chunks.joined()
    }

    /// Converts complex section-page fields to simple fields while retaining the cached value.
    /// The body copy is replaced by a first-page header field later because Word may leave it stale.
    private static func simplifyingSectionPagesFields(in xml: String) -> String {
        guard let beginRegex = Self.fldBeginRegex,
              let endRegex = Self.fldEndRegex else { return xml }

        var result = xml
        var searchStart = result.startIndex
        while searchStart < result.endIndex {
            let searchRange = NSRange(searchStart..<result.endIndex, in: result)
            guard let beginMatch = beginRegex.firstMatch(in: result, range: searchRange),
                  let beginRange = Range(beginMatch.range, in: result),
                  let endMatch = endRegex.firstMatch(in: result, range: NSRange(beginRange.upperBound..<result.endIndex, in: result)),
                  let endRange = Range(endMatch.range, in: result) else { break }

            let fieldRange = beginRange.lowerBound..<endRange.upperBound
            let fieldXML = String(result[fieldRange])
            let folded = fieldXML.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            if folded.contains("sectionpages") || folded.contains("numpages"),
               let textRegex = Self.tTagCaptureRegex,
               let textMatch = textRegex.firstMatch(in: fieldXML, range: NSRange(fieldXML.startIndex..<fieldXML.endIndex, in: fieldXML)),
               let valueRange = Range(textMatch.range(at: 1), in: fieldXML) {
                let cachedValue = String(fieldXML[valueRange])
                let simpleField = "<w:fldSimple w:instr=\"SECTIONPAGES\"><w:r><w:rPr><w:i/></w:rPr><w:t>\(cachedValue)</w:t></w:r></w:fldSimple>"
                result.replaceSubrange(fieldRange, with: simpleField)
                searchStart = result.index(fieldRange.lowerBound, offsetBy: simpleField.count)
            } else {
                searchStart = endRange.upperBound
            }
        }
        return result
    }

    /// Applies one readable, consistent typeface and size while keeping emphasis,
    /// underlining, color, superscripts, and other run formatting from the source.
    private static func normalizeTypography(in xml: String, profile: DocxLayoutProfile = .preserveTemplate) -> String {
        let halfPts = max(24, profile.fontHalfPoints)
        let defaultFont = "<w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/>"
        let defaultSize = "<w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/>"
        let fontAndSize = defaultFont + defaultSize

        var pass1 = xml
        if let propertiesRegex = Self.rPrBlockRegex {
            let nsXML = xml as NSString
            let matches = propertiesRegex.matches(in: xml, range: NSRange(location: 0, length: nsXML.length))
            if !matches.isEmpty {
                var chunks: [String] = []
                chunks.reserveCapacity(matches.count * 2 + 1)
                var cursor = 0
                for match in matches {
                    let r = match.range
                    if r.location > cursor {
                        chunks.append(nsXML.substring(with: NSRange(location: cursor, length: r.location - cursor)))
                    }
                    var properties = nsXML.substring(with: r)
                    if properties.hasSuffix("/>") {
                        chunks.append("<w:rPr>\(fontAndSize)</w:rPr>")
                        cursor = r.location + r.length
                        continue
                    }
                    if let fontsRegex = Self.rFontsTagRegex, properties.contains("<w:rFonts") {
                        properties = fontsRegex.stringByReplacingMatches(in: properties, range: NSRange(location: 0, length: (properties as NSString).length), withTemplate: "")
                    }

                    // Preserve tiny watermark sizes (e.g. w:val="2") while unifying all visible text runs.
                    var hasTinyHiddenSize = false
                    if properties.contains("<w:sz"),
                       let szCheckRegex = Self.szValCheckRegex,
                       let szMatch = szCheckRegex.firstMatch(in: properties, range: NSRange(location: 0, length: (properties as NSString).length)),
                       let valRange = Range(szMatch.range(at: 1), in: properties),
                       let pts = Int(properties[valRange]), pts < 16 {
                        hasTinyHiddenSize = true
                    }

                    let hasExplicitSize = properties.contains("<w:sz")
                    if profile.forceUniformFontSize && !hasTinyHiddenSize && hasExplicitSize,
                       let szRegex = Self.szAnyTagRegex {
                        properties = szRegex.stringByReplacingMatches(in: properties, range: NSRange(location: 0, length: (properties as NSString).length), withTemplate: "")
                    }

                    if properties.contains("<w:rStyle"),
                       let rStyleRegex = Self.rStyleTagRegex,
                       let rStyleMatch = rStyleRegex.firstMatch(in: properties, range: NSRange(location: 0, length: (properties as NSString).length)),
                       let rStyleRange = Range(rStyleMatch.range, in: properties) {
                        properties.insert(contentsOf: defaultFont, at: rStyleRange.upperBound)
                    } else if let opening = properties.range(of: ">") {
                        properties.insert(contentsOf: defaultFont, at: opening.upperBound)
                    }

                    if (profile.forceUniformFontSize && !hasTinyHiddenSize) || !hasExplicitSize {
                        if let latePropertyRegex = Self.lateRunPropertyRegex,
                           let lateProperty = latePropertyRegex.firstMatch(in: properties, range: NSRange(location: 0, length: (properties as NSString).length)),
                           let sizeInsertion = Range(lateProperty.range, in: properties)?.lowerBound {
                            properties.insert(contentsOf: defaultSize, at: sizeInsertion)
                        } else if let close = properties.range(of: "</w:rPr>") {
                            properties.insert(contentsOf: defaultSize, at: close.lowerBound)
                        }
                    }
                    chunks.append(properties)
                    cursor = r.location + r.length
                }
                if cursor < nsXML.length {
                    chunks.append(nsXML.substring(with: NSRange(location: cursor, length: nsXML.length - cursor)))
                }
                pass1 = chunks.joined()
            }
        }

        // Some Word runs inherit their font only from a style. Give non-self-closing runs
        // explicit properties too so template styles cannot switch the typeface.
        if let bareRunRegex = Self.bareRunOpenRegex {
            let nsPass1 = pass1 as NSString
            let matches = bareRunRegex.matches(in: pass1, range: NSRange(location: 0, length: nsPass1.length))
            if !matches.isEmpty {
                let insertedRPr = "<w:rPr>\(fontAndSize)</w:rPr>"
                var chunks: [String] = []
                chunks.reserveCapacity(matches.count * 2 + 1)
                var cursor = 0
                for match in matches {
                    let end = match.range.location + match.range.length
                    chunks.append(nsPass1.substring(with: NSRange(location: cursor, length: end - cursor)))
                    chunks.append(insertedRPr)
                    cursor = end
                }
                if cursor < nsPass1.length {
                    chunks.append(nsPass1.substring(with: NSRange(location: cursor, length: nsPass1.length - cursor)))
                }
                return chunks.joined()
            }
        }
        return pass1
    }

    private static func ensureExamHeader(in xml: String, info: ExamExportInfo, code: Int, pageCount: Int = 4, fontHalfPoints: Int = 24) -> String {
        let headSlice = xml.prefix(12_000)
        let folded = headSlice.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard !(folded.contains("ho va ten") && folded.contains("ma de") && folded.contains("nam hoc")) else { return xml }
        return examHeaderXML(info: info, code: code, pageCount: pageCount, fontHalfPoints: fontHalfPoints) + xml
    }

    private static func examHeaderXML(info: ExamExportInfo, code: Int, pageCount: Int = 4, fontHalfPoints: Int = 24) -> String {
        let halfPts = max(24, fontHalfPoints)
        let school = info.school.isEmpty ? "TRƯỜNG THCS VÀ THPT PHÚ TÂN" : info.school
        let group = info.group.isEmpty ? "TỔ LÝ - TIN" : info.group
        let title = info.title.isEmpty ? "ĐỀ KIỂM TRA THƯỜNG XUYÊN LẦN 1" : info.title
        let academicYear = info.academicYear.isEmpty ? "2026 - 2027" : info.academicYear
        let subject = info.subject.isEmpty ? "VẬT LÍ" : info.subject
        let grade = info.grade.isEmpty || subject.range(of: "\\b\(NSRegularExpression.escapedPattern(for: info.grade))\\s*$", options: [.regularExpression, .caseInsensitive]) != nil ? "" : " \(info.grade)"
        let duration = info.durationMinutes.isEmpty ? "45" : info.durationMinutes
        let borders = "<w:top w:val=\"nil\"/><w:left w:val=\"nil\"/><w:bottom w:val=\"nil\"/><w:right w:val=\"nil\"/><w:insideH w:val=\"nil\"/><w:insideV w:val=\"nil\"/>"
        let pageCountRun = "<w:r><w:rPr><w:i/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>(Đề thi có \(pageCount) trang)</w:t></w:r>"
        let headerCellLeft = "<w:tc><w:tcPr><w:tcW w:w=\"4933\" w:type=\"dxa\"/></w:tcPr><w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>\(escape(school))</w:t><w:br/></w:r><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:b/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>\(escape(group))</w:t><w:br/><w:br/></w:r><w:r><w:t>--------------------</w:t><w:br/></w:r>\(pageCountRun)</w:p></w:tc>"
        let headerCellRight = "<w:tc><w:tcPr><w:tcW w:w=\"4933\" w:type=\"dxa\"/></w:tcPr><w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:b/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>\(escape(title))</w:t><w:br/></w:r><w:r><w:rPr><w:b/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>NĂM HỌC \(escape(academicYear))</w:t><w:br/></w:r><w:r><w:rPr><w:b/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>MÔN: \(escape(subject + grade))</w:t><w:br/></w:r><w:r><w:rPr><w:i/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>Thời gian làm bài: \(escape(duration)) phút</w:t></w:r></w:p></w:tc>"
        let headerTable = "<w:tbl><w:tblPr><w:tblStyle w:val=\"TDTN_Table\"/><w:tblW w:type=\"auto\" w:w=\"0\"/><w:tblBorders>\(borders)</w:tblBorders></w:tblPr><w:tblGrid><w:gridCol w:w=\"4933\"/><w:gridCol w:w=\"4933\"/></w:tblGrid><w:tr>\(headerCellLeft)\(headerCellRight)</w:tr></w:tbl><w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/></w:pPr></w:p>"
        let studentTable = "<w:tbl><w:tblPr><w:tblStyle w:val=\"TDTN_Table\"/><w:tblW w:type=\"auto\" w:w=\"0\"/><w:tblBorders><w:top w:val=\"nil\"/><w:left w:val=\"nil\"/><w:bottom w:val=\"nil\"/><w:right w:val=\"nil\"/><w:insideH w:val=\"nil\"/><w:insideV w:val=\"nil\"/></w:tblBorders></w:tblPr><w:tblGrid><w:gridCol w:w=\"5920\"/><w:gridCol w:w=\"1973\"/><w:gridCol w:w=\"1973\"/></w:tblGrid><w:tr><w:tc><w:tcPr><w:tcW w:w=\"5920\" w:type=\"dxa\"/><w:tcBorders><w:bottom w:sz=\"8\" w:val=\"single\" w:color=\"000000\"/></w:tcBorders></w:tcPr><w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>Họ và tên: ..............................................................</w:t></w:r></w:p></w:tc><w:tc><w:tcPr><w:tcW w:w=\"1973\" w:type=\"dxa\"/><w:tcBorders><w:bottom w:sz=\"8\" w:val=\"single\" w:color=\"000000\"/></w:tcBorders></w:tcPr><w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>SBD: ................</w:t></w:r></w:p></w:tc><w:tc><w:tcPr><w:tcW w:w=\"1973\" w:type=\"dxa\"/><w:tcBorders><w:bottom w:sz=\"8\" w:val=\"single\" w:color=\"000000\"/></w:tcBorders></w:tcPr><w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:b/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/></w:rPr><w:t>Mã đề \(code)</w:t></w:r></w:p></w:tc></w:tr></w:tbl><w:p><w:pPr><w:spacing w:before=\"0\" w:after=\"0\" w:line=\"240\" w:lineRule=\"auto\"/></w:pPr></w:p>"
        return headerTable + studentTable
    }

    private static func generatedFooter(code: Int, rightTabPosition: Int, pageCount: Int = 4, fontHalfPoints: Int = 24) -> String {
        let halfPts = max(24, fontHalfPoints)
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:ftr xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:p><w:pPr><w:tabs><w:tab w:val=\"right\" w:pos=\"\(rightTabPosition)\"/></w:tabs><w:jc w:val=\"left\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr><w:t>Mã đề \(code)</w:t><w:tab/></w:r><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr><w:t xml:space=\"preserve\">Trang </w:t></w:r><w:fldSimple w:instr=\"PAGE\"><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr><w:t>1</w:t></w:r></w:fldSimple><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr><w:t>/</w:t></w:r><w:fldSimple w:instr=\"SECTIONPAGES\"><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr><w:t>\(pageCount)</w:t></w:r></w:fldSimple></w:p></w:ftr>"
    }

    static func parseTemplateBody(_ body: String) -> TemplateBody {
        var result = TemplateBody()
        var currentPart: TemplatePart?
        var currentQuestion: TemplateQuestion?
        var currentQuestionHasOptions = false

        func isBlankSpacerBlock(_ block: String) -> Bool {
            guard block.hasPrefix("<w:p"), !block.hasPrefix("<w:pPr") else { return false }
            let hasVisible = !visibleText(in: block).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasVisual = block.contains("<w:drawing") || block.contains("<m:oMath") || block.contains("<w:pict") || block.contains("<w:object")
            return !hasVisible && !hasVisual
        }

        func finishQuestion() {
            guard var question = currentQuestion else { return }
            let isEssayPart = currentPart?.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains("tu luan") == true
                || currentPart?.name == "Phần IV"
                || (currentPart?.leadingBlocks.contains(where: { WordImportService.isEssayInstruction(visibleText(in: $0)) }) == true)
            if !isEssayPart {
                while let last = question.blocks.last, isBlankSpacerBlock(last) {
                    question.blocks.removeLast()
                }
            }
            currentPart?.questions.append(question)
            currentQuestion = nil
            currentQuestionHasOptions = false
        }
        func finishPart() {
            finishQuestion()
            if var part = currentPart {
                while let last = part.leadingBlocks.last, isBlankSpacerBlock(last) {
                    part.leadingBlocks.removeLast()
                }
                result.parts.append(part)
            }
            currentPart = nil
        }

        for block in topLevelXMLBlocks(in: body) {
            let text = visibleText(in: block).trimmingCharacters(in: .whitespacesAndNewlines)

            if text.isEmpty {
                if currentQuestion != nil {
                    currentQuestion?.blocks.append(block)
                } else if currentPart != nil {
                    currentPart?.leadingBlocks.append(block)
                } else {
                    result.leadingBlocks.append(block)
                }
                continue
            }

            let hasNumPr = block.contains("<w:numPr>") || block.contains("<w:numPr ")
            if let explicitNumber = detectedQuestionNumber(in: text) {
                if currentPart == nil { currentPart = TemplatePart(name: "Phần I") }
                finishQuestion()
                currentQuestion = TemplateQuestion(sourceNumber: explicitNumber, blocks: [block])
                currentQuestionHasOptions = false
                continue
            }

            if let partName = detectedPart(in: text) {
                finishPart()
                currentPart = TemplatePart(name: partName, leadingBlocks: [block])
                continue
            }

            if isPartInstruction(text, hasActiveQuestion: currentQuestion != nil) {
                if currentPart != nil {
                    currentPart?.leadingBlocks.append(block)
                } else {
                    result.leadingBlocks.append(block)
                }
                continue
            }

            if hasNumPr {
                if currentPart == nil { currentPart = TemplatePart(name: "Phần I") }
                finishQuestion()
                let nextNum = (currentPart?.questions.count ?? 0) + 1
                currentQuestion = TemplateQuestion(sourceNumber: nextNum, blocks: [block])
                currentQuestionHasOptions = false
                continue
            }

            let isEssayPart = currentPart?.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains("tu luan") == true || currentPart?.name == "Phần IV" || (currentPart?.leadingBlocks.contains(where: { WordImportService.isEssayInstruction(visibleText(in: $0)) }) == true)
            let isTrueFalsePart = samePart(currentPart?.name ?? "", "Phần II")
            let isOpt = isOptionOrAssertionText(text, allowDotAssertion: isTrueFalsePart) && !isEssayPart
            if isOpt {
                currentQuestionHasOptions = true
                if currentQuestion != nil {
                    currentQuestion?.blocks.append(block)
                } else {
                    if currentPart == nil { currentPart = TemplatePart(name: "Phần I") }
                    let nextNum = (currentPart?.questions.count ?? 0) + 1
                    currentQuestion = TemplateQuestion(sourceNumber: nextNum, blocks: [block])
                }
                continue
            }

            // Normal text (non-option):
            if currentQuestion != nil && currentQuestionHasOptions && !isEssayPart {
                if currentPart == nil { currentPart = TemplatePart(name: "Phần I") }
                finishQuestion()
                let nextNum = (currentPart?.questions.count ?? 0) + 1
                currentQuestion = TemplateQuestion(sourceNumber: nextNum, blocks: [block])
                currentQuestionHasOptions = false
                continue
            }

            if currentQuestion != nil {
                currentQuestion?.blocks.append(block)
            } else if currentPart != nil {
                currentPart?.leadingBlocks.append(block)
            } else {
                result.leadingBlocks.append(block)
            }
        }
        finishPart()
        return result
    }

    private static func isOptionOrAssertionText(_ text: String, allowDotAssertion: Bool = false) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: #"^[A-D]\s*[:.]"#, options: .regularExpression) != nil ||
           trimmed.range(of: allowDotAssertion ? #"^[a-d]\s*[:\)\.]"# : #"^[a-d]\s*[:\)]"#, options: .regularExpression) != nil {
            return true
        }
        let inlineRegex = allowDotAssertion ? Self.inlineOptionCheckAllowDotRegex : Self.inlineOptionCheckRegex
        guard let regex = inlineRegex else { return false }
        let matches = regex.matches(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed))
        for m in matches {
            guard let range = Range(m.range, in: trimmed) else { continue }
            if !WordImportService.isPrecededByDegreeOrUnit(in: trimmed, before: range.lowerBound) {
                let after = trimmed[range.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n.,;:"))
                if !after.isEmpty {
                    return true
                }
            }
        }
        return false
    }

    static func isPartInstruction(_ text: String, hasActiveQuestion: Bool = false) -> Bool {
        WordImportService.isPartInstruction(text, hasActiveQuestion: hasActiveQuestion)
    }

    private static func isHeaderBlock(_ text: String) -> Bool {
        if isPartInstruction(text) { return true }
        if detectedPart(in: text) != nil { return true }
        let upper = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).uppercased()
        let prefixes = [
            "TRUONG ", "SO GD", "PHONG GD", "DE THI", "DE KIEM TRA", "NAM HOC",
            "MON HOC", "MON:", "THOI GIAN", "HO VA TEN", "SO BAO DANH", "MA DE",
            "HOC KY", "HK1", "HK2", "BANG DAP AN", "HUONG DAN CHAM"
        ]
        return prefixes.contains { upper.contains($0) }
    }

    private static func topLevelXMLBlocks(in xml: String) -> [String] {
        guard let regex = Self.xmlTokenRegex else { return [xml] }
        let nsXML = xml as NSString
        let matches = regex.matches(in: xml, range: NSRange(location: 0, length: nsXML.length))
        var stack: [String] = []
        var blockStartLoc: Int?
        var blocks: [String] = []
        blocks.reserveCapacity(max(16, matches.count / 12))

        for match in matches {
            let token = nsXML.substring(with: match.range)
            let name = nsXML.substring(with: match.range(at: 1))
            let isClosing = token.hasPrefix("</")
            let isSelfClosing = token.hasSuffix("/>")
            if isClosing {
                if !stack.isEmpty { _ = stack.popLast() }
                if stack.isEmpty, let startLoc = blockStartLoc {
                    let endLoc = match.range.location + match.range.length
                    let blk = nsXML.substring(with: NSRange(location: startLoc, length: endLoc - startLoc))
                    let normalizedBlocks = splitBlockIfInstructionAndQuestion(blk).flatMap { splitParagraphAtSoftBreaks($0) }
                    blocks.append(contentsOf: normalizedBlocks)
                    blockStartLoc = nil
                }
            } else if isSelfClosing {
                if stack.isEmpty {
                    if let startLoc = blockStartLoc {
                        let blk = nsXML.substring(with: NSRange(location: startLoc, length: match.range.location - startLoc))
                        let normalizedBlocks = splitBlockIfInstructionAndQuestion(blk).flatMap { splitParagraphAtSoftBreaks($0) }
                        blocks.append(contentsOf: normalizedBlocks)
                    }
                    blocks.append(token)
                    blockStartLoc = nil
                }
            } else {
                if stack.isEmpty { blockStartLoc = match.range.location }
                stack.append(name)
            }
        }
        if let startLoc = blockStartLoc, startLoc < nsXML.length {
            let blk = nsXML.substring(with: NSRange(location: startLoc, length: nsXML.length - startLoc))
            let normalizedBlocks = splitBlockIfInstructionAndQuestion(blk).flatMap { splitParagraphAtSoftBreaks($0) }
            blocks.append(contentsOf: normalizedBlocks)
        }
        return blocks
    }

    /// Splits a top-level paragraph at soft line breaks (`<w:br/>`) when the resulting lines
    /// contain options, assertions, or new question boundaries so export shuffles and cleans them cleanly.
    private static func splitParagraphAtSoftBreaks(_ block: String) -> [String] {
        guard block.hasPrefix("<w:p"), !block.hasPrefix("<w:pPr"),
              block.contains("<w:br"),
              let pOpenRange = block.range(of: #"<w:p(?:\s+[^<>]*(?<!/))?>"#, options: .regularExpression),
              let pClose = block.range(of: "</w:p>", options: .backwards)?.lowerBound,
              pOpenRange.upperBound <= pClose else {
            return [block]
        }

        let openTag = String(block[pOpenRange])
        let afterOpen = String(block[pOpenRange.upperBound..<pClose])
        let pPr: String
        let inner: String
        if let pPrRegex = Self.pPrPrefixRegex,
           let match = pPrRegex.firstMatch(in: afterOpen, range: NSRange(afterOpen.startIndex..<afterOpen.endIndex, in: afterOpen)),
           let pPrRange = Range(match.range(at: 1), in: afterOpen) {
            pPr = String(afterOpen[pPrRange])
            inner = String(afterOpen[pPrRange.upperBound...])
        } else {
            pPr = ""
            inner = afterOpen
        }

        var continuationPPr = pPr
        if let numPrRegex = Self.numPrAnyRegex, continuationPPr.contains("<w:numPr") {
            continuationPPr = numPrRegex.stringByReplacingMatches(in: continuationPPr, range: NSRange(continuationPPr.startIndex..<continuationPPr.endIndex, in: continuationPPr), withTemplate: "")
        }

        guard let tokenRegex = Self.xmlTokenRegex else {
            return [block]
        }

        var stack: [String] = []
        var directRunOpen = ""
        var directRunRPr = ""
        var capturingDirectRPr = false
        var directRPrStart: String.Index?

        var rawBodies: [String] = []
        var segmentPrefix = ""
        var segmentStart = inner.startIndex

        for match in tokenRegex.matches(in: inner, range: NSRange(inner.startIndex..<inner.endIndex, in: inner)) {
            guard let range = Range(match.range, in: inner),
                  let nameRange = Range(match.range(at: 1), in: inner) else { continue }
            let token = String(inner[range])
            let name = String(inner[nameRange])
            let isClosing = token.hasPrefix("</")
            let isSelfClosing = token.hasSuffix("/>")

            let isSoftBreak = name == "w:br"
                && isSelfClosing
                && token.range(of: #"w:type\s*=\s*["'](?:page|column)["']"#, options: [.regularExpression, .caseInsensitive]) == nil

            if isSoftBreak && stack.isEmpty {
                rawBodies.append(segmentPrefix + String(inner[segmentStart..<range.lowerBound]))
                segmentPrefix = ""
                segmentStart = range.upperBound
                continue
            }
            if isSoftBreak && stack == ["w:r"] {
                rawBodies.append(segmentPrefix + String(inner[segmentStart..<range.lowerBound]) + "</w:r>")
                segmentPrefix = directRunOpen + directRunRPr
                segmentStart = range.upperBound
                continue
            }

            if isClosing {
                if capturingDirectRPr, name == "w:rPr", stack == ["w:r", "w:rPr"], let start = directRPrStart {
                    directRunRPr = String(inner[start..<range.upperBound])
                    capturingDirectRPr = false
                    directRPrStart = nil
                } else if name == "w:r", stack == ["w:r"] {
                    directRunOpen = ""
                    directRunRPr = ""
                    capturingDirectRPr = false
                    directRPrStart = nil
                }
                if !stack.isEmpty { _ = stack.popLast() }
            } else if isSelfClosing {
                if stack == ["w:r"], name == "w:rPr" {
                    directRunRPr = token
                }
            } else {
                if stack.isEmpty, name == "w:r" {
                    directRunOpen = token
                    directRunRPr = ""
                    capturingDirectRPr = false
                    directRPrStart = nil
                } else if stack == ["w:r"], name == "w:rPr" {
                    capturingDirectRPr = true
                    directRPrStart = range.lowerBound
                }
                stack.append(name)
            }
        }
        rawBodies.append(segmentPrefix + String(inner[segmentStart...]))
        guard rawBodies.count > 1 else { return [block] }

        let emptyRunRegex = Self.emptyRunRegex
        var paragraphs: [String] = []
        for rawBody in rawBodies {
            var cleanedBody = rawBody
            if let emptyRunRegex {
                cleanedBody = emptyRunRegex.stringByReplacingMatches(
                    in: cleanedBody,
                    range: NSRange(cleanedBody.startIndex..<cleanedBody.endIndex, in: cleanedBody),
                    withTemplate: ""
                )
            }
            let hasVisible = !visibleText(in: cleanedBody).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasVisualContent = cleanedBody.contains("<w:drawing") || cleanedBody.contains("<m:oMath") || cleanedBody.contains("<w:pict") || cleanedBody.contains("<w:object")
            guard hasVisible || hasVisualContent else { continue }
            let segPPr = paragraphs.isEmpty ? pPr : continuationPPr
            paragraphs.append("\(openTag)\(segPPr)\(cleanedBody)</w:p>")
        }

        let shouldSplit = paragraphs.count > 1 && paragraphs.dropFirst().contains { paragraph in
            let lineText = visibleText(in: paragraph).trimmingCharacters(in: .whitespacesAndNewlines)
            return isOptionOrAssertionText(lineText) || detectedQuestionNumber(in: lineText) != nil
        }
        return shouldSplit ? paragraphs : [block]
    }

    private static func splitBlockIfInstructionAndQuestion(_ block: String) -> [String] {
        guard block.hasPrefix("<w:p") else { return [block] }
        let text = visibleText(in: block).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let qRegex = Self.instrSplitRegex,
              let match = qRegex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
              match.range.location > 0,
              isPartInstruction(text) else {
            return [block]
        }
        guard let runRegex = Self.runBlockRegex else { return [block] }
        let nsBlock = block as NSString
        let runMatches = runRegex.matches(in: block, range: NSRange(location: 0, length: nsBlock.length))
        guard !runMatches.isEmpty else { return [block] }

        var splitIndex = -1
        for (i, rm) in runMatches.enumerated() {
            let runText = visibleText(in: nsBlock.substring(with: rm.range))
            if qRegex.firstMatch(in: runText, range: NSRange(location: 0, length: (runText as NSString).length)) != nil {
                splitIndex = i
                break
            }
        }
        guard splitIndex > 0,
              let splitRange = Range(runMatches[splitIndex].range, in: block),
              let paragraphEnd = block.range(of: "</w:p>", options: .backwards)?.lowerBound else {
            return [block]
        }

        let openTag: String
        if let openMatch = block.range(of: #"<w:p\b[^>]*>"#, options: .regularExpression) {
            openTag = String(block[openMatch])
        } else {
            openTag = "<w:p>"
        }
        let pPr: String
        let bodyStart: String.Index
        if let pPrRegex = Self.pPrBlockRegex,
           let pPrMatch = pPrRegex.firstMatch(in: block, range: NSRange(location: 0, length: nsBlock.length)),
           let pPrRange = Range(pPrMatch.range, in: block) {
            pPr = String(block[pPrRange])
            bodyStart = pPrRange.upperBound
        } else {
            pPr = "<w:pPr/>"
            bodyStart = block.range(of: ">")?.upperBound ?? block.startIndex
        }

        let splitPoint = splitRange.lowerBound
        guard bodyStart <= splitPoint, splitPoint <= paragraphEnd else { return [block] }
        let p1Body = String(block[bodyStart..<splitPoint])
        let p2Body = String(block[splitPoint..<paragraphEnd])
        let p1 = "\(openTag)\(pPr)\(p1Body)</w:p>"
        let p2 = "\(openTag)\(pPr)\(p2Body)</w:p>"
        return [p1, p2]
    }

    private static func visibleText(in xml: String) -> String {
        var cleaned = xml
        if (cleaned.contains("<mc:Fallback") || cleaned.contains("<w:delText") || cleaned.contains("<w:instrText")),
           let ignoreRegex = Self.ignoreVisibleTextRegex {
            cleaned = ignoreRegex.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(location: 0, length: (cleaned as NSString).length),
                withTemplate: ""
            )
        }
        guard let regex = Self.visibleTextNodeRegex else { return xml }
        let nsCleaned = cleaned as NSString
        var pieces: [String] = []
        for match in regex.matches(in: cleaned, range: NSRange(location: 0, length: nsCleaned.length)) {
            let r1 = match.range(at: 1)
            if r1.location != NSNotFound {
                pieces.append(unescapeXML(nsCleaned.substring(with: r1)))
            } else if match.range(at: 2).location != NSNotFound {
                pieces.append(" ")
            }
        }
        let joined = pieces.joined()
        if let spaceRegex = Self.multiSpaceRegex {
            return spaceRegex.stringByReplacingMatches(in: joined, range: NSRange(location: 0, length: (joined as NSString).length), withTemplate: " ")
        }
        return joined
    }

    private static func detectedPart(in text: String) -> String? {
        WordImportService.detectPart(in: text)?.name
    }

    private static func detectedQuestionNumber(in text: String) -> Int? {
        guard let regex = Self.questionNumberDetectRegex else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range), let numberRange = Range(match.range(at: 1), in: text) else { return nil }
        return Int(text[numberRange])
    }

    private struct OptionSegment {
        var label: String
        var pPr: String
        var runs: String
    }

    private struct OptionBlockConfig {
        var pPr: String
        var prefix: String
        var optionCount: Int
    }

    private static func isWhitespaceOrTabOnlyFragment(_ fragment: String) -> Bool {
        let hasVisual = fragment.contains("<w:drawing") || fragment.contains("<m:oMath") || fragment.contains("<w:pict") || fragment.contains("<w:object")
        guard !hasVisual else { return false }
        return visibleText(in: fragment).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func cleanOptionRuns(_ runs: String) -> String {
        var r = runs
        // 1. Strip any leading runs that contain only <w:tab/> and/or whitespace/empty <w:t>.
        if let leadingRunRegex = Self.leadingWhitespaceRunRegex {
            while let match = leadingRunRegex.firstMatch(in: r, range: NSRange(location: 0, length: (r as NSString).length)),
                  match.range.length > 0 {
                let candidate = (r as NSString).substring(with: match.range)
                guard isWhitespaceOrTabOnlyFragment(candidate) else { break }
                r = (r as NSString).replacingCharacters(in: match.range, with: "")
            }
        }
        // 2. Strip leading <w:tab/> (and preceding whitespace-only <w:t>) inside the first run.
        if r.contains("<w:tab"),
           let leadingInRunRegex = Self.leadingTabsInRunRegex {
            r = leadingInRunRegex.stringByReplacingMatches(in: r, range: NSRange(location: 0, length: (r as NSString).length), withTemplate: "$1")
        }
        // 3. Strip any trailing runs that contain only <w:tab/> and/or whitespace/empty <w:t>.
        if let trailingRunRegex = Self.trailingWhitespaceRunRegex {
            while let match = trailingRunRegex.firstMatch(in: r, range: NSRange(location: 0, length: (r as NSString).length)),
                  match.range.length > 0 {
                let candidate = (r as NSString).substring(with: match.range)
                guard isWhitespaceOrTabOnlyFragment(candidate) else { break }
                r = (r as NSString).replacingCharacters(in: match.range, with: "")
            }
        }
        // 4. Strip all trailing <w:tab/> and trailing whitespace-only <w:t> inside the last run.
        if r.contains("<w:tab") {
            let nsR = r as NSString
            if let lastRunRegex = Self.runBlockRegex,
               let lastMatch = lastRunRegex.matches(in: r, range: NSRange(location: 0, length: nsR.length)).last {
                var lastRun = nsR.substring(with: lastMatch.range)
                if let trailingInsideRun = Self.trailingTabsInRunRegex {
                    let updatedLast = trailingInsideRun.stringByReplacingMatches(in: lastRun, range: NSRange(location: 0, length: (lastRun as NSString).length), withTemplate: "$1")
                    if updatedLast != lastRun {
                        lastRun = updatedLast
                        r = nsR.replacingCharacters(in: lastMatch.range, with: lastRun)
                    }
                }
            }
        }
        // 5. Replace any remaining internal <w:tab/> inside an option run with a single space
        // so inline option alignment tabs never jump past their assigned column tab stop.
        if r.contains("<w:tab"), !r.contains("<w:tbl"), !r.contains("<w:txbxContent"), !r.contains("<m:oMath"),
           let anyTabRegex = Self.anyTabTagRegex {
            r = anyTabRegex.stringByReplacingMatches(in: r, range: NSRange(location: 0, length: (r as NSString).length), withTemplate: "<w:t xml:space=\"preserve\"> </w:t>")
        }
        // 6. Collapse excessive trailing spaces before </w:t>.
        if let reg = Self.trailingMultiSpaceRegex {
            r = reg.stringByReplacingMatches(in: r, range: NSRange(location: 0, length: (r as NSString).length), withTemplate: " $2")
        }
        return r
    }

    private static func splitRunAtLabels(_ runXML: String, trueFalse: Bool) -> [String] {
        guard let textRegex = Self.tTagCaptureRegex,
              let runClose = runXML.range(of: "</w:r>", options: .backwards)?.lowerBound else {
            return [runXML]
        }

        let runOpen: String
        if let openMatch = runXML.range(of: #"<w:r\b[^>]*>"#, options: .regularExpression) {
            runOpen = String(runXML[openMatch])
        } else {
            runOpen = "<w:r>"
        }

        let rPr: String
        let bodyStart: String.Index
        if let rPrRegex = Self.rPrBlockRegex,
           let rPrMatch = rPrRegex.firstMatch(in: runXML, range: NSRange(runXML.startIndex..<runClose, in: runXML)),
           let rPrRange = Range(rPrMatch.range, in: runXML) {
            rPr = String(runXML[rPrRange])
            bodyStart = rPrRange.upperBound
        } else {
            rPr = ""
            bodyStart = runXML.range(of: ">")?.upperBound ?? runXML.startIndex
        }

        guard bodyStart <= runClose else { return [runXML] }
        let inner = String(runXML[bodyStart..<runClose])
        let textMatches = textRegex.matches(in: inner, range: NSRange(inner.startIndex..<inner.endIndex, in: inner))
        guard !textMatches.isEmpty else { return [runXML] }

        guard let labelRegex = trueFalse ? Self.splitLabelTfRegex : Self.splitLabelMcRegex else { return [runXML] }

        // Check quickly if any <w:t> actually needs splitting
        var needsSplit = false
        for tm in textMatches {
            guard let valRange = Range(tm.range(at: 1), in: inner) else { continue }
            let decoded = unescapeXML(String(inner[valRange]))
            for m in labelRegex.matches(in: decoded, range: NSRange(decoded.startIndex..<decoded.endIndex, in: decoded)) {
                if let capRange = Range(m.range(at: 1), in: decoded),
                   !WordImportService.isPrecededByDegreeOrUnit(in: decoded, before: capRange.lowerBound) {
                    needsSplit = true
                    break
                }
            }
            if needsSplit { break }
        }
        guard needsSplit else { return [runXML] }

        var runs: [String] = []
        var currentBody = ""
        var cursor = inner.startIndex

        for tm in textMatches {
            guard let fullRange = Range(tm.range, in: inner),
                  let valRange = Range(tm.range(at: 1), in: inner) else { continue }
            if fullRange.lowerBound > cursor {
                currentBody += String(inner[cursor..<fullRange.lowerBound])
            }
            let decoded = unescapeXML(String(inner[valRange]))
            let labelMatches = labelRegex.matches(in: decoded, range: NSRange(decoded.startIndex..<decoded.endIndex, in: decoded))
            var lastIdx = decoded.startIndex
            for lm in labelMatches {
                guard let capRange = Range(lm.range(at: 1), in: decoded) else { continue }
                let splitIdx = capRange.lowerBound
                if WordImportService.isPrecededByDegreeOrUnit(in: decoded, before: splitIdx) {
                    continue
                }
                if splitIdx > lastIdx {
                    let chunk = String(decoded[lastIdx..<splitIdx])
                    currentBody += "<w:t xml:space=\"preserve\">\(escape(chunk))</w:t>"
                }
                if !currentBody.isEmpty {
                    runs.append("\(runOpen)\(rPr)\(currentBody)</w:r>")
                    currentBody = ""
                }
                lastIdx = splitIdx
            }
            if lastIdx < decoded.endIndex {
                let tail = String(decoded[lastIdx...])
                currentBody += "<w:t xml:space=\"preserve\">\(escape(tail))</w:t>"
            }
            cursor = fullRange.upperBound
        }
        if cursor < inner.endIndex {
            currentBody += String(inner[cursor...])
        }
        if !currentBody.isEmpty {
            runs.append("\(runOpen)\(rPr)\(currentBody)</w:r>")
        }
        return runs.isEmpty ? [runXML] : runs
    }

    private static func splitCombinedParagraphRuns(_ block: String, trueFalse: Bool) -> String {
        guard let paragraphEnd = block.range(of: "</w:p>", options: .backwards)?.lowerBound else { return block }
        let pPrEnd: String.Index
        if let match = Self.pPrBlockRegex?.firstMatch(in: block, range: NSRange(block.startIndex..<block.endIndex, in: block)),
           let range = Range(match.range, in: block) {
            pPrEnd = range.upperBound
        } else {
            pPrEnd = block.startIndex
        }

        let prefix = String(block[..<pPrEnd])
        let body = String(block[pPrEnd..<paragraphEnd])
        let suffix = String(block[paragraphEnd...])

        guard let runRegex = Self.runBlockRegex else { return block }
        let matches = runRegex.matches(in: body, range: NSRange(body.startIndex..<body.endIndex, in: body))
        guard !matches.isEmpty else { return block }

        var newRuns: [String] = []
        var lastIndex = body.startIndex
        for m in matches {
            guard let rRange = Range(m.range, in: body) else { continue }
            if rRange.lowerBound > lastIndex {
                newRuns.append(String(body[lastIndex..<rRange.lowerBound]))
            }
            let runXML = String(body[rRange])
            newRuns.append(contentsOf: splitRunAtLabels(runXML, trueFalse: trueFalse))
            lastIndex = rRange.upperBound
        }
        if lastIndex < body.endIndex {
            newRuns.append(String(body[lastIndex...]))
        }
        return prefix + newRuns.joined() + suffix
    }

    private static func extractParagraphsFromTable(_ tableXML: String) -> [String] {
        guard let regex = Self.pCloseOrOpenRegex else { return [] }
        let matches = regex.matches(in: tableXML, range: NSRange(tableXML.startIndex..<tableXML.endIndex, in: tableXML))
        var depth = 0
        var startIdx: String.Index?
        var paragraphs: [String] = []
        for match in matches {
            guard let range = Range(match.range, in: tableXML) else { continue }
            let token = String(tableXML[range])
            if token.hasPrefix("</") {
                if depth > 0 { depth -= 1 }
                if depth == 0, let s = startIdx {
                    paragraphs.append(String(tableXML[s..<range.upperBound]))
                    startIdx = nil
                }
            } else if token.hasSuffix("/>") {
                if depth == 0 {
                    paragraphs.append(token)
                }
            } else {
                if depth == 0 { startIdx = range.lowerBound }
                depth += 1
            }
        }
        return paragraphs
    }

    private static func reorderedOptionTable(_ tableXML: String, sourceIndices: [Int], trueFalse: Bool, fontHalfPoints: Int = 24) -> String? {
        guard let regex = Self.tcCloseOrOpenRegex else { return nil }
        let matches = regex.matches(in: tableXML, range: NSRange(tableXML.startIndex..<tableXML.endIndex, in: tableXML))
        var depth = 0
        var cellStart: String.Index?
        var cellRanges: [Range<String.Index>] = []
        for m in matches {
            guard let range = Range(m.range, in: tableXML) else { continue }
            let token = String(tableXML[range])
            if token.hasPrefix("</") {
                if depth > 0 { depth -= 1 }
                if depth == 0, let s = cellStart {
                    cellRanges.append(s..<range.upperBound)
                    cellStart = nil
                }
            } else if !token.hasSuffix("/>") {
                if depth == 0 { cellStart = range.lowerBound }
                depth += 1
            }
        }

        struct OptionCell {
            let range: Range<String.Index>
            let label: String
            let prefix: String
            let body: String
        }

        var optionCells: [OptionCell] = []
        for cellRange in cellRanges {
            let cellXML = String(tableXML[cellRange])
            let cellText = visibleText(in: cellXML).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cellText.isEmpty else { continue }
            if trueFalse {
                let extracted = WordImportService.extractTrueFalseAssertions(from: cellText, markedTexts: [], allowDot: true)
                guard extracted.count == 1 else { return nil }
            } else {
                let extracted = WordImportService.extractMultipleChoiceOptions(from: cellText, markedTexts: [])
                guard extracted.count == 1 else { return nil }
            }
            guard let choice = choiceText(in: cellXML, trueFalse: trueFalse) else { return nil }

            let bodyStart: String.Index
            if let tcPrEnd = cellXML.range(of: "</w:tcPr>")?.upperBound {
                bodyStart = tcPrEnd
            } else if let tcPrSelf = cellXML.range(of: "<w:tcPr/>")?.upperBound {
                bodyStart = tcPrSelf
            } else if let openEnd = cellXML.range(of: ">")?.upperBound {
                bodyStart = openEnd
            } else {
                return nil
            }
            guard let closeStart = cellXML.range(of: "</w:tc>", options: .backwards)?.lowerBound,
                  bodyStart <= closeStart else { return nil }
            let prefix = String(cellXML[..<bodyStart])
            let body = stripAnswerFormatting(in: String(cellXML[bodyStart..<closeStart]))
            optionCells.append(OptionCell(range: cellRange, label: choice.label, prefix: prefix, body: body))
        }

        guard optionCells.count == sourceIndices.count,
              sourceIndices.allSatisfy({ optionCells.indices.contains($0) }) else {
            return nil
        }

        let sortedByLabel = optionCells.sorted {
            trueFalse ? ($0.label.lowercased() < $1.label.lowercased()) : ($0.label.uppercased() < $1.label.uppercased())
        }

        var result = tableXML
        for newIdx in (0..<optionCells.count).reversed() {
            let targetSlot = optionCells[newIdx]
            let srcCell = sortedByLabel[sourceIndices[newIdx]]
            let lbl = label(at: newIdx, trueFalse: trueFalse)
            let updatedBody = replacingChoiceLabel(in: srcCell.body, label: lbl, trueFalse: trueFalse, fontHalfPoints: fontHalfPoints)
            result.replaceSubrange(targetSlot.range, with: targetSlot.prefix + updatedBody + "</w:tc>")
        }
        return result
    }

    private static func extractOptionData(from optionBlocks: [String], trueFalse: Bool) -> (segments: [OptionSegment], configs: [OptionBlockConfig]) {
        guard let runRegex = Self.runBlockRegex,
              let textRegex = Self.tTagCaptureRegex,
              let pPrRegex = Self.pPrBlockRegex,
              let startRegex = trueFalse ? Self.optStartTfRegex : Self.optStartMcRegex,
              let singleRegex = trueFalse ? Self.optSingleTfRegex : Self.optSingleMcRegex else {
            return ([], [])
        }

        var allSegments: [OptionSegment] = []
        var configs: [OptionBlockConfig] = []

        for originalBlock in optionBlocks {
            guard !originalBlock.hasPrefix("<w:tbl") else { continue }
            let block = splitCombinedParagraphRuns(originalBlock, trueFalse: trueFalse)
            guard let paragraphEnd = block.range(of: "</w:p>", options: .backwards)?.lowerBound else { continue }

            let pPrMatch = pPrRegex.firstMatch(in: block, range: NSRange(block.startIndex..<block.endIndex, in: block))
            let pPr: String
            let pPrEnd: String.Index
            if let pPrMatch, let range = Range(pPrMatch.range, in: block) {
                pPr = String(block[range])
                pPrEnd = range.upperBound
            } else {
                pPr = "<w:pPr/>"
                pPrEnd = block.startIndex
            }

            let runMatches = runRegex.matches(in: block, range: NSRange(block.startIndex..<paragraphEnd, in: block))
            var runsWithText: [(range: Range<String.Index>, text: String)] = []
            for rm in runMatches {
                guard let range = Range(rm.range, in: block) else { continue }
                let run = String(block[range])
                var texts: [String] = []
                for tm in textRegex.matches(in: run, range: NSRange(run.startIndex..<run.endIndex, in: run)) {
                    guard let vRange = Range(tm.range(at: 1), in: run) else { continue }
                    texts.append(unescapeXML(String(run[vRange])))
                }
                runsWithText.append((range: range, text: texts.joined()))
            }

            var optStarts: [String.Index] = []
            var optLabels: [String] = []
            for i in 0..<runsWithText.count {
                let item = runsWithText[i]
                let t = item.text
                if let m = startRegex.firstMatch(in: t, range: NSRange(t.startIndex..<t.endIndex, in: t)),
                   let capRange = Range(m.range(at: 1), in: t) {
                    optStarts.append(item.range.lowerBound)
                    let lbl = String(t[capRange])
                    optLabels.append(trueFalse ? lbl.lowercased() : lbl.uppercased())
                } else if let sm = singleRegex.firstMatch(in: t, range: NSRange(t.startIndex..<t.endIndex, in: t)),
                          let scapRange = Range(sm.range(at: 1), in: t),
                          i + 1 < runsWithText.count {
                    let nextT = runsWithText[i + 1].text
                    let punctPat = trueFalse ? #"^\s*[:\)\.]"# : #"^\s*[:.]"#
                    if nextT.range(of: punctPat, options: .regularExpression) != nil {
                        optStarts.append(item.range.lowerBound)
                        let lbl = String(t[scapRange])
                        optLabels.append(trueFalse ? lbl.lowercased() : lbl.uppercased())
                    }
                }
            }

            let prefix: String
            if let firstStart = optStarts.first, firstStart > pPrEnd {
                prefix = String(block[pPrEnd..<firstStart])
            } else {
                prefix = ""
            }

            var blockSegs: [OptionSegment] = []
            for i in 0..<optStarts.count {
                let start = optStarts[i]
                let nextStart = (i + 1 < optStarts.count) ? optStarts[i + 1] : paragraphEnd
                let rawRuns = String(block[start..<nextStart])
                let cleaned = cleanOptionRuns(rawRuns)
                blockSegs.append(OptionSegment(label: optLabels[i], pPr: pPr, runs: cleaned))
            }

            allSegments.append(contentsOf: blockSegs)
            configs.append(OptionBlockConfig(pPr: pPr, prefix: prefix, optionCount: blockSegs.count))
        }

        return (allSegments, configs)
    }

    private static let uppercaseLabels = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z"]
    private static let lowercaseLabels = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m", "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"]

    private static func label(at index: Int, trueFalse: Bool) -> String {
        let pool = trueFalse ? lowercaseLabels : uppercaseLabels
        return pool.indices.contains(index) ? pool[index] : String(index + 1)
    }

    private static func isAnswerKeyText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let regex = Self.answerKeyPrefixRegex,
           regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)) != nil {
            return true
        }
        if let regex = Self.answerKeyNumberRegex,
           regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)) != nil {
            return true
        }
        return false
    }

    private static func renderQuestion(
        _ question: TemplateQuestion,
        mixed: MixedQuestion,
        profile: DocxLayoutProfile = .preserveTemplate,
        printableWidth: Int = 9866
    ) -> [String] {
        let blocks = question.blocks
        guard !blocks.isEmpty else { return [] }

        // For Essay (Tự luận): keep all question content intact, update number and normalize spacing/keep attributes.
        if mixed.type == .essay {
            var essayBlocks = blocks
            if !essayBlocks.isEmpty {
                essayBlocks[0] = replacingQuestionNumber(in: essayBlocks[0], with: mixed.number, profile: profile)
                for idx in essayBlocks.indices.dropFirst() {
                    essayBlocks[idx] = cleanStemParagraph(essayBlocks[idx], profile: profile)
                }
            }
            return essayBlocks
        }

        // For Short Answer (Part III): filter out teacher answer key lines like "A. 44", "Đáp án: 44", "ĐÁP ÁN: 44", "KQ: 44"
        if mixed.type == .shortAnswer {
            var resultBlocks: [String] = []
            for (idx, block) in blocks.enumerated() {
                let t = visibleText(in: block).trimmingCharacters(in: .whitespacesAndNewlines)
                if idx == 0 {
                    let splitFirst = splitStemIfContainsImage(block)
                    if splitFirst.count > 1 {
                        resultBlocks.append(replacingQuestionNumber(in: splitFirst[0], with: mixed.number, profile: profile))
                        for extra in splitFirst.dropFirst() {
                            resultBlocks.append(cleanStemParagraph(extra, profile: profile))
                        }
                    } else {
                        resultBlocks.append(replacingQuestionNumber(in: block, with: mixed.number, profile: profile))
                    }
                } else {
                    if isAnswerKeyText(t) {
                        continue
                    }
                    resultBlocks.append(cleanStemParagraph(block, profile: profile))
                }
            }
            return resultBlocks
        }

        let isTrueFalse = mixed.type == .trueFalse
        let desiredOptions = isTrueFalse ? mixed.assertions : mixed.options
        let labels = (0..<max(desiredOptions.count, 26)).map { label(at: $0, trueFalse: isTrueFalse) }
        let sourceIndices = isTrueFalse ? mixed.sourceAssertionIndices : mixed.sourceOptionIndices

        let firstOptionIndex = blocks.indices.dropFirst().firstIndex(where: { isOptionOrAssertionText(visibleText(in: blocks[$0]), allowDotAssertion: isTrueFalse) }) ?? blocks.count
        var stemBlocks = Array(blocks[..<firstOptionIndex])
        let rawOptionBlocks = Array(blocks[firstOptionIndex...])

        let splitFirst = splitStemIfContainsImage(stemBlocks[0])
        if splitFirst.count > 1 {
            stemBlocks[0] = replacingQuestionNumber(in: splitFirst[0], with: mixed.number, profile: profile)
            for (idx, extra) in splitFirst.dropFirst().enumerated() {
                stemBlocks.insert(cleanStemParagraph(extra, profile: profile), at: 1 + idx)
            }
        } else {
            stemBlocks[0] = replacingQuestionNumber(in: stemBlocks[0], with: mixed.number, profile: profile)
        }
        for i in 1..<stemBlocks.count {
            stemBlocks[i] = cleanStemParagraph(stemBlocks[i], profile: profile)
        }

        guard !desiredOptions.isEmpty, !rawOptionBlocks.isEmpty else { return stemBlocks + rawOptionBlocks }

        let halfPts = max(24, profile.fontHalfPoints)
        // Handle options laid out in a Word table (<w:tbl>) safely without corrupting XML tags.
        if rawOptionBlocks.count == 1, rawOptionBlocks[0].hasPrefix("<w:tbl"),
           sourceIndices.count == desiredOptions.count,
           let updatedTable = reorderedOptionTable(rawOptionBlocks[0], sourceIndices: sourceIndices, trueFalse: isTrueFalse, fontHalfPoints: halfPts) {
            return stemBlocks + [normalizeOptionSpacingInContainer(updatedTable, profile: profile)]
        }

        let optionBlocks = rawOptionBlocks.flatMap { block -> [String] in
            let cleaned = stripAnswerFormatting(in: block)
            if cleaned.hasPrefix("<w:tbl") {
                return extractParagraphsFromTable(cleaned)
            }
            return [cleaned]
        }
        guard !optionBlocks.isEmpty else { return stemBlocks + rawOptionBlocks }

        let (segments, _) = extractOptionData(from: optionBlocks, trueFalse: isTrueFalse)
        let lineSpacing = max(240, profile.lineSpacing240)
        if segments.count == desiredOptions.count,
           sourceIndices.count == desiredOptions.count,
           sourceIndices.allSatisfy({ segments.indices.contains($0) }) {
            var sortedSegments = segments
            sortedSegments.sort { isTrueFalse ? ($0.label.lowercased() < $1.label.lowercased()) : ($0.label.uppercased() < $1.label.uppercased()) }

            var relabelledOptions: [String] = []
            for (newIdx, srcIdx) in sourceIndices.enumerated() {
                guard sortedSegments.indices.contains(srcIdx) else { continue }
                let seg = sortedSegments[srcIdx]
                let lbl = label(at: newIdx, trueFalse: isTrueFalse)
                let relabelled = replacingChoiceLabel(in: seg.runs, label: lbl, trueFalse: isTrueFalse, fontHalfPoints: halfPts)
                relabelledOptions.append(relabelled)
            }

            func effectiveLength(_ runs: String) -> Double {
                let visible = visibleText(in: runs).trimmingCharacters(in: .whitespacesAndNewlines)
                let textLen = visible.reduce(0.0) { $0 + ($1.isUppercase ? 1.2 : 1.0) }
                var mathLen = 0.0
                if let regex = Self.styleWidthPtRegex {
                    let nsText = runs as NSString
                    let matches = regex.matches(in: runs, range: NSRange(location: 0, length: nsText.length))
                    if !matches.isEmpty {
                        for m in matches {
                            if let r = Range(m.range(at: 1), in: runs), let pt = Double(runs[r]) {
                                mathLen += max(1.5, pt / 6.5)
                            }
                        }
                    } else {
                        let mathCount = Double(max(0, runs.components(separatedBy: "<w:object").count - 1) + max(0, runs.components(separatedBy: "<m:oMath").count - 1))
                        mathLen = mathCount * 5.0
                    }
                } else {
                    let mathCount = Double(max(0, runs.components(separatedBy: "<w:object").count - 1) + max(0, runs.components(separatedBy: "<m:oMath").count - 1))
                    mathLen = mathCount * 5.0
                }
                return textLen + mathLen
            }
            let optionLengths = relabelledOptions.map { effectiveLength($0) }
            let maxOptionLen = optionLengths.max() ?? 0
            let totalOptionLen = optionLengths.reduce(0, +)

            let tabRun = "<w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr><w:tab/></w:r>"
            let limits = optionColumnLimits(printableWidth: printableWidth, fontSizePt: profile.fontSizePt)

            let pPr1Line = "<w:pPr><w:tabs><w:tab w:val=\"left\" w:pos=\"360\"/><w:tab w:val=\"left\" w:pos=\"\(360 + limits.quarterStep)\"/><w:tab w:val=\"left\" w:pos=\"\(360 + 2 * limits.quarterStep)\"/><w:tab w:val=\"left\" w:pos=\"\(360 + 3 * limits.quarterStep)\"/></w:tabs><w:spacing w:before=\"\(profile.optionBeforeTwips)\" w:after=\"\(profile.optionAfterTwips)\" w:line=\"\(lineSpacing)\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr></w:pPr>"

            let pPr2Lines = "<w:pPr><w:tabs><w:tab w:val=\"left\" w:pos=\"360\"/><w:tab w:val=\"left\" w:pos=\"\(360 + limits.halfStep)\"/></w:tabs><w:spacing w:before=\"\(profile.optionBeforeTwips)\" w:after=\"\(profile.optionAfterTwips)\" w:line=\"\(lineSpacing)\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr></w:pPr>"

            let pPr4Lines = "<w:pPr><w:tabs><w:tab w:val=\"left\" w:pos=\"360\"/></w:tabs><w:spacing w:before=\"\(profile.optionBeforeTwips)\" w:after=\"\(profile.optionAfterTwips)\" w:line=\"\(lineSpacing)\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr></w:pPr>"

            var reorderedParagraphs: [String] = []
            if relabelledOptions.count == 4 {
                if maxOptionLen <= Double(limits.maxChars1Col) && totalOptionLen <= Double(limits.maxChars1Col * 4 - 4) {
                    let p = "<w:p>\(pPr1Line)\(tabRun)\(relabelledOptions[0])\(tabRun)\(relabelledOptions[1])\(tabRun)\(relabelledOptions[2])\(tabRun)\(relabelledOptions[3])</w:p>"
                    reorderedParagraphs = [p]
                } else if maxOptionLen <= Double(limits.maxChars2Col) {
                    let p1 = "<w:p>\(pPr2Lines)\(tabRun)\(relabelledOptions[0])\(tabRun)\(relabelledOptions[1])</w:p>"
                    let p2 = "<w:p>\(pPr2Lines)\(tabRun)\(relabelledOptions[2])\(tabRun)\(relabelledOptions[3])</w:p>"
                    reorderedParagraphs = [p1, p2]
                } else {
                    reorderedParagraphs = relabelledOptions.map { "<w:p>\(pPr4Lines)\(tabRun)\($0)</w:p>" }
                }
            } else if relabelledOptions.count == 2 {
                if maxOptionLen <= Double(limits.maxChars2Col) {
                    let p = "<w:p>\(pPr2Lines)\(tabRun)\(relabelledOptions[0])\(tabRun)\(relabelledOptions[1])</w:p>"
                    reorderedParagraphs = [p]
                } else {
                    reorderedParagraphs = relabelledOptions.map { "<w:p>\(pPr4Lines)\(tabRun)\($0)</w:p>" }
                }
            } else {
                reorderedParagraphs = relabelledOptions.map { "<w:p>\(pPr4Lines)\(tabRun)\($0)</w:p>" }
            }

            return stemBlocks + reorderedParagraphs
        }

        let choiceBlocks = blocks.enumerated().compactMap { index, block -> (Int, String, String)? in
            guard let choice = choiceText(in: block, trueFalse: isTrueFalse) else { return nil }
            return (index, choice.label, normalizedContent(choice.content))
        }
        if choiceBlocks.count == 1,
           sourceIndices.count == desiredOptions.count,
           sourceIndices != Array(desiredOptions.indices),
           let split = splitCombinedChoiceParagraph(stripAnswerFormatting(in: blocks[choiceBlocks[0].0]), sourceIndices: sourceIndices, labels: labels, trueFalse: isTrueFalse, fontHalfPoints: halfPts) {
            var output = blocks
            output.replaceSubrange(choiceBlocks[0].0...choiceBlocks[0].0, with: split.map { normalizeOptionSpacingInContainer($0, profile: profile) })
            if !output.isEmpty {
                output[0] = replacingQuestionNumber(in: output[0], with: mixed.number, profile: profile)
            }
            return output
        }
        guard choiceBlocks.count >= desiredOptions.count, let insertionIndex = choiceBlocks.first?.0 else {
            return stemBlocks + optionBlocks.map { normalizeOptionSpacingInContainer($0, profile: profile) }
        }
        var available = choiceBlocks
        var reordered: [String] = []
        for (index, option) in desiredOptions.enumerated() {
            let found: (Int, String, String)
            if sourceIndices.count == desiredOptions.count,
               sourceIndices.indices.contains(index),
               sourceIndices[index] >= 0,
               sourceIndices[index] < choiceBlocks.count {
                found = choiceBlocks[sourceIndices[index]]
                available.removeAll { $0.0 == found.0 }
            } else {
                guard let wanted = choiceText(in: option, trueFalse: isTrueFalse),
                      let foundIndex = available.firstIndex(where: { $0.2 == normalizedContent(wanted.content) }) else {
                    return stemBlocks + optionBlocks.map { normalizeOptionSpacingInContainer($0, profile: profile) }
                }
                found = available.remove(at: foundIndex)
            }
            let lbl = label(at: index, trueFalse: isTrueFalse)
            let updatedOption = replacingChoiceLabel(in: stripAnswerFormatting(in: blocks[found.0]), label: lbl, trueFalse: isTrueFalse, fontHalfPoints: halfPts)
            reordered.append(normalizeOptionSpacingInContainer(updatedOption, profile: profile))
        }
        let choiceIndices = Set(choiceBlocks.map(\.0))
        var output: [String] = []
        for (index, block) in blocks.enumerated() {
            if index == insertionIndex { output.append(contentsOf: reordered) }
            if !choiceIndices.contains(index) {
                output.append(index == 0 ? replacingQuestionNumber(in: block, with: mixed.number, profile: profile) : cleanStemParagraph(block, profile: profile))
            }
        }
        return output
    }

    private static func normalizeOptionSpacingInContainer(_ xml: String, profile: DocxLayoutProfile) -> String {
        guard profile.forceUniformFontSize else { return xml }
        let lineSpacing = max(240, profile.lineSpacing240)
        var result = xml
        if let spacingRegex = Self.spacingTagRegex {
            result = spacingRegex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result), withTemplate: "")
        }
        if let keepRegex = Self.keepTagRegex {
            result = keepRegex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result), withTemplate: "")
        }
        let spacingTag = "<w:spacing w:before=\"\(profile.optionBeforeTwips)\" w:after=\"\(profile.optionAfterTwips)\" w:line=\"\(lineSpacing)\" w:lineRule=\"auto\"/>"
        result = result.replacingOccurrences(of: "</w:pPr>", with: "\(spacingTag)</w:pPr>")
        if let pPrSelfRegex = Self.pPrSelfCloseRegex, result.contains("<w:pPr") {
            result = pPrSelfRegex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result), withTemplate: "<w:pPr>\(spacingTag)</w:pPr>")
        }
        return result
    }

    private static func splitCombinedChoiceParagraph(_ xml: String, sourceIndices: [Int], labels: [String], trueFalse: Bool, fontHalfPoints: Int = 24) -> [String]? {
        guard let runRegex = Self.runBlockRegex,
              let textRegex = Self.tTagCaptureRegex,
              let labelRegex = trueFalse ? Self.splitChoiceTfRegex : Self.splitChoiceMcRegex,
              let paragraphEnd = xml.range(of: "</w:p>")?.lowerBound else { return nil }

        var optionStarts: [String.Index] = []
        for match in runRegex.matches(in: xml, range: NSRange(xml.startIndex..<paragraphEnd, in: xml)) {
            guard let runRange = Range(match.range, in: xml) else { continue }
            let run = String(xml[runRange])
            guard let textMatch = textRegex.firstMatch(in: run, range: NSRange(run.startIndex..<run.endIndex, in: run)),
                  let valueRange = Range(textMatch.range(at: 1), in: run) else { continue }
            let value = unescapeXML(String(run[valueRange]))
            if labelRegex.firstMatch(in: value, range: NSRange(value.startIndex..<value.endIndex, in: value)) != nil {
                optionStarts.append(runRange.lowerBound)
            }
        }
        guard optionStarts.count >= sourceIndices.count,
              sourceIndices.allSatisfy({ optionStarts.indices.contains($0) }),
              let first = optionStarts.first else { return nil }

        func withoutTabs(_ value: String) -> String {
            guard let tabRunRegex = Self.tabRunStripRegex else { return value }
            return tabRunRegex.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..<value.endIndex, in: value), withTemplate: "")
        }
        let prefix = withoutTabs(String(xml[..<first]))
        var segments: [String] = []
        for index in sourceIndices {
            let start = optionStarts[index]
            let nextStart = optionStarts.first(where: { $0 > start }) ?? paragraphEnd
            let sourceSegment = withoutTabs(String(xml[start..<nextStart]))
            let lbl = label(at: segments.count, trueFalse: trueFalse)
            segments.append(prefix + replacingChoiceLabel(in: sourceSegment, label: lbl, trueFalse: trueFalse, fontHalfPoints: fontHalfPoints) + "</w:p>")
        }
        return segments
    }

    private static func choiceText(in xml: String, trueFalse: Bool) -> (label: String, content: String)? {
        let text = visibleText(in: xml).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = trueFalse ? Self.choiceTextTfRegex : Self.choiceTextMcRegex else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range), let labelRange = Range(match.range(at: 1), in: text), let contentRange = Range(match.range(at: 2), in: text) else { return nil }
        return (String(text[labelRange]), String(text[contentRange]))
    }

    private static func normalizedContent(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func containsActualImage(_ xml: String) -> Bool {
        xml.contains("<w:drawing") ||
        xml.contains("<pic:pic") ||
        xml.contains("<a:blip") ||
        (xml.contains("<v:imagedata") && !xml.contains("ProgID=\"Equation") && !xml.contains("o:ole=") && !xml.contains("Equation.DSMT4")) ||
        (xml.contains("<w:pict") && !xml.contains("ProgID=\"Equation") && !xml.contains("o:ole=") && !xml.contains("Equation.DSMT4"))
    }

    private static func isImageParagraph(_ xml: String) -> Bool {
        guard containsActualImage(xml) else { return false }
        let textLen = visibleText(in: xml).trimmingCharacters(in: .whitespacesAndNewlines).count
        return textLen <= 35
    }

    private static func isCaptionParagraph(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 40 else { return false }
        let folded = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased()
        let prefixes = ["hinh ", "hinh.", "hinh:", "do thi ", "do thi.", "so do ", "bang "]
        return prefixes.contains { folded.hasPrefix($0) }
    }

    private static func splitStemIfContainsImage(_ xml: String) -> [String] {
        guard xml.hasPrefix("<w:p"), containsActualImage(xml) else { return [xml] }
        let textLen = visibleText(in: xml).trimmingCharacters(in: .whitespacesAndNewlines).count
        guard textLen > 25 else { return [xml] }

        // Only split when the image <w:r> is a direct child of the outer <w:p> (not inside <w:hyperlink>, <mc:AlternateContent>, or nested <w:txbxContent>)
        // and represents an actual visual image rather than a pure textbox shape.
        guard let regex = Self.imageRunRegex else {
            return [xml]
        }
        let imageMatch = regex.matches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)).first { match in
            guard let range = Range(match.range, in: xml) else { return false }
            let runXML = String(xml[range])
            let isPureTextbox = runXML.contains("<w:txbxContent") && !runXML.contains("<pic:pic") && !runXML.contains("<a:blip")
            return !isPureTextbox
        }
        guard let match = imageMatch,
              let imgRange = Range(match.range, in: xml) else {
            return [xml]
        }

        let beforeImg = String(xml[..<imgRange.lowerBound])
        var pDepth = 0
        var hyperlinkDepth = 0
        var altContentDepth = 0
        if let tokenRegex = Self.imageDepthTokenRegex {
            for tokenMatch in tokenRegex.matches(in: beforeImg, range: NSRange(beforeImg.startIndex..<beforeImg.endIndex, in: beforeImg)) {
                guard let tokenRange = Range(tokenMatch.range, in: beforeImg),
                      let nameRange = Range(tokenMatch.range(at: 1), in: beforeImg) else { continue }
                let token = String(beforeImg[tokenRange])
                let name = String(beforeImg[nameRange])
                if token.hasPrefix("</") {
                    if name == "w:p" { pDepth -= 1 }
                    else if name == "w:hyperlink" { hyperlinkDepth -= 1 }
                    else { altContentDepth -= 1 }
                } else if !token.hasSuffix("/>") {
                    if name == "w:p" { pDepth += 1 }
                    else if name == "w:hyperlink" { hyperlinkDepth += 1 }
                    else { altContentDepth += 1 }
                }
            }
        }
        guard pDepth == 1, hyperlinkDepth == 0, altContentDepth == 0 else {
            return [xml]
        }

        let textPart = beforeImg + "</w:p>"
        let imgPart = "<w:p>" + String(xml[imgRange.lowerBound...])
        return [textPart, imgPart]
    }

    private static func cleanStemParagraph(_ xml: String, profile: DocxLayoutProfile = .preserveTemplate) -> String {
        guard !xml.hasPrefix("<w:tbl") else { return xml }
        var cleanXml = xml
        if cleanXml.contains("<w:numPr"), let numPrRegex = Self.numPrBlockRegex {
            cleanXml = numPrRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(location: 0, length: (cleanXml as NSString).length), withTemplate: "")
        }
        if cleanXml.contains("<w:pStyle"), let pStyleRegex = Self.pStyleTagRegex {
            cleanXml = pStyleRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(location: 0, length: (cleanXml as NSString).length), withTemplate: "")
        }
        if cleanXml.contains("<w:ind"), let indRegex = Self.indTagRegex {
            cleanXml = indRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(location: 0, length: (cleanXml as NSString).length), withTemplate: "")
        }
        if cleanXml.contains("<w:spacing"), let spacingRegex = Self.spacingTagRegex {
            cleanXml = spacingRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(location: 0, length: (cleanXml as NSString).length), withTemplate: "")
        }
        if cleanXml.contains("<w:tabs"), let tabsRegex = Self.tabsBlockRegex {
            cleanXml = tabsRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(location: 0, length: (cleanXml as NSString).length), withTemplate: "")
        }
        if cleanXml.contains("<w:jc"), let jcRegex = Self.jcTagRegex {
            cleanXml = jcRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(location: 0, length: (cleanXml as NSString).length), withTemplate: "")
        }
        if (cleanXml.contains("<w:keepNext") || cleanXml.contains("<w:keepLines") || cleanXml.contains("<w:pageBreakBefore")),
           let keepRegex = Self.keepTagRegex {
            cleanXml = keepRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(location: 0, length: (cleanXml as NSString).length), withTemplate: "")
        }

        let hasImage = isImageParagraph(cleanXml)
        let visText = visibleText(in: cleanXml)
        let isCaption = isCaptionParagraph(visText)

        // Detect captions/notes right-aligned via repeated leading <w:tab/>s or >=10 leading spaces.
        var isRightAlignedNote = false
        if !hasImage {
            let splitBody = splitParagraphHeaderAndBody(cleanXml)
            let bodyPart = splitBody.body
            let leadingTabCount = countLeadingTabsBeforeText(in: bodyPart)
            let hasTrailingOrMidTabs = bodyPart.components(separatedBy: "<w:tab").count - 1 > leadingTabCount
            let rawFirstText = firstNonEmptyTextValue(in: bodyPart)
            let leadingSpaceCount = rawFirstText.prefix(while: { $0 == " " }).count
            if !hasTrailingOrMidTabs && (leadingTabCount >= 2 || leadingSpaceCount >= 10) && !visText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                isRightAlignedNote = true
                cleanXml = stripLeadingTabsInStem(cleanXml, alsoStripLeadingSpaces: true)
            } else if leadingTabCount > 0 {
                cleanXml = stripLeadingTabsInStem(cleanXml, alsoStripLeadingSpaces: false)
            }
        }

        let jcVal: String
        if hasImage || isCaption {
            jcVal = "center"
        } else if isRightAlignedNote {
            jcVal = "right"
        } else {
            jcVal = "both"
        }

        if hasImage {
            if let tabRunRegex = Self.tabRunStripRegex {
                cleanXml = tabRunRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml), withTemplate: "")
            }
            cleanXml = cleanXml.replacingOccurrences(of: "<wp:align>left</wp:align>", with: "<wp:align>center</wp:align>")
        }

        let lineSpacing = max(240, profile.lineSpacing240)
        let standardElements = "<w:spacing w:before=\"\(profile.stemBeforeTwips)\" w:after=\"\(profile.stemAfterTwips)\" w:line=\"\(lineSpacing)\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"\(jcVal)\"/>"

        if let pPrRegex = Self.pPrBlockRegex,
           let match = pPrRegex.firstMatch(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml)),
           let range = Range(match.range, in: cleanXml) {
            if let closeTag = cleanXml.range(of: "</w:pPr>", range: range) {
                cleanXml.insert(contentsOf: standardElements, at: closeTag.lowerBound)
            }
        } else if let selfCloseRegex = Self.pPrSelfCloseRegex,
                  let match = selfCloseRegex.firstMatch(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml)),
                  let range = Range(match.range, in: cleanXml) {
            cleanXml.replaceSubrange(range, with: "<w:pPr>\(standardElements)</w:pPr>")
        } else if let pRegex = Self.safePOpenRegex,
                  let match = pRegex.firstMatch(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml)),
                  let range = Range(match.range, in: cleanXml) {
            cleanXml.insert(contentsOf: "<w:pPr>\(standardElements)</w:pPr>", at: range.upperBound)
        }

        return cleanXml
    }

    private static func splitParagraphHeaderAndBody(_ xml: String) -> (prefix: String, body: String) {
        if let pPrRegex = Self.pPrBlockRegex,
           let match = pPrRegex.firstMatch(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)),
           let range = Range(match.range, in: xml) {
            return (String(xml[..<range.upperBound]), String(xml[range.upperBound...]))
        }
        if let openRegex = Self.safePOpenRegex,
           let match = openRegex.firstMatch(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)),
           let range = Range(match.range, in: xml) {
            return (String(xml[..<range.upperBound]), String(xml[range.upperBound...]))
        }
        return ("", xml)
    }

    private static func countLeadingTabsBeforeText(in body: String) -> Int {
        guard body.contains("<w:tab") else { return 0 }
        let nsBody = body as NSString
        guard let tokenRegex = Self.xmlTokenRegex else { return 0 }
        var tabs = 0
        var inText = false
        for match in tokenRegex.matches(in: body, range: NSRange(location: 0, length: nsBody.length)) {
            let token = nsBody.substring(with: match.range)
            let name = nsBody.substring(with: match.range(at: 1))
            if name == "w:tab" && !token.hasPrefix("</") {
                tabs += 1
            } else if name == "w:t" && !token.hasPrefix("</") && !token.hasSuffix("/>") {
                inText = true
                let textStart = match.range.location + match.range.length
                let closeRange = nsBody.range(of: "</w:t>", options: [], range: NSRange(location: textStart, length: nsBody.length - textStart))
                if closeRange.location != NSNotFound {
                    let content = nsBody.substring(with: NSRange(location: textStart, length: closeRange.location - textStart))
                    if !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return tabs
                    }
                }
            } else if name == "w:drawing" || name == "w:pict" || name == "m:oMath" {
                return tabs
            }
            _ = inText
        }
        return tabs
    }

    private static func firstNonEmptyTextValue(in body: String) -> String {
        let nsBody = body as NSString
        guard let tRegex = Self.tTagCaptureRegex else { return "" }
        for match in tRegex.matches(in: body, range: NSRange(location: 0, length: nsBody.length)) {
            let val = unescapeXML(nsBody.substring(with: match.range(at: 1)))
            if !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return val
            }
        }
        return ""
    }

    private static func stripLeadingTabsInStem(_ xml: String, alsoStripLeadingSpaces: Bool = false) -> String {
        guard xml.contains("<w:tab") || alsoStripLeadingSpaces else { return xml }
        let split = splitParagraphHeaderAndBody(xml)
        let prefix = split.prefix
        var body = split.body

        // 1. Strip any leading whitespace/tab-only <w:r>...</w:r> runs.
        if let leadingRunRegex = Self.leadingWhitespaceRunRegex {
            while let match = leadingRunRegex.firstMatch(in: body, range: NSRange(location: 0, length: (body as NSString).length)),
                  match.range.length > 0 {
                let candidate = (body as NSString).substring(with: match.range)
                guard isWhitespaceOrTabOnlyFragment(candidate) else { break }
                body = (body as NSString).replacingCharacters(in: match.range, with: "")
            }
        }

        // 2. Inside the first remaining <w:r>, strip leading <w:tab/>s and preceding whitespace-only <w:t>s.
        if let reg = Self.leadingTabsInRunRegex {
            body = reg.stringByReplacingMatches(in: body, range: NSRange(location: 0, length: (body as NSString).length), withTemplate: "$1")
        }

        // 3. Optionally strip leading spaces inside the first <w:t> (for space-padded right-aligned notes).
        if alsoStripLeadingSpaces,
           let spaceInFirstT = Self.leadingSpacesInFirstTRegex {
            body = spaceInFirstT.stringByReplacingMatches(in: body, range: NSRange(location: 0, length: (body as NSString).length), withTemplate: "$1")
        }

        return prefix + body
    }

    private static func stripQuestionLabel(from xml: String) -> (xml: String, pointsText: String, detectedSep: String) {
        guard let regex = Self.tTagCaptureRegex else {
            return (xml, "", ".")
        }
        let nsXml = xml as NSString
        let matches = regex.matches(in: xml, range: NSRange(location: 0, length: nsXml.length))
        guard !matches.isEmpty else { return (xml, "", ".") }

        var fullText = ""
        var nodeSpans: [(range: NSRange, start: Int, end: Int, val: String)] = []
        for m in matches {
            let valRange = m.range(at: 1)
            let rawVal = unescapeXML(nsXml.substring(with: valRange))
            let start = fullText.utf16.count
            fullText += rawVal
            nodeSpans.append((valRange, start, fullText.utf16.count, rawVal))
        }

        guard let labelRegex = Self.questionStripLabelRegex,
              let mLabel = labelRegex.firstMatch(in: fullText, range: NSRange(location: 0, length: (fullText as NSString).length)) else {
            return (xml, "", ".")
        }

        var sep1 = ""
        if mLabel.range(at: 1).location != NSNotFound {
            sep1 = (fullText as NSString).substring(with: mLabel.range(at: 1))
        } else if mLabel.range(at: 2).location != NSNotFound {
            sep1 = (fullText as NSString).substring(with: mLabel.range(at: 2))
        }
        var pointsText = ""
        if mLabel.range(at: 3).location != NSNotFound {
            let pts = (fullText as NSString).substring(with: mLabel.range(at: 3)).trimmingCharacters(in: .whitespaces)
            if !pts.isEmpty { pointsText = " " + pts }
        }
        var sep2 = ""
        if mLabel.range(at: 4).location != NSNotFound {
            sep2 = (fullText as NSString).substring(with: mLabel.range(at: 4))
        }
        let allSep = sep1 + sep2
        let detectedSep = (allSep.contains(":") || allSep.contains("：")) ? ":" : "."

        let charsToRemove = mLabel.range.location + mLabel.range.length
        var newXml = xml
        for span in nodeSpans.reversed() {
            guard let swiftRange = Range(span.range, in: newXml) else { continue }
            if span.end <= charsToRemove {
                newXml.replaceSubrange(swiftRange, with: "")
            } else if span.start < charsToRemove && charsToRemove < span.end {
                let sliceIdx = charsToRemove - span.start
                let remVal = (span.val as NSString).substring(from: sliceIdx)
                newXml.replaceSubrange(swiftRange, with: escape(remVal))
            }
        }

        if let emptyRunRegex = Self.emptyTextOnlyRunRegex {
            newXml = emptyRunRegex.stringByReplacingMatches(in: newXml, range: NSRange(location: 0, length: (newXml as NSString).length), withTemplate: "")
        }

        return (newXml, pointsText, detectedSep)
    }

    /// Inserts a run at the start of the first `<w:p>` element (after `<w:pPr>`),
    /// expanding self-closing `<w:p/>` safely so runs never sit outside `<w:p>`.
    private static func insertingLeadingRun(_ run: String, intoFirstParagraphOf xml: String) -> String? {
        guard let regex = Self.firstParagraphInsertRegex,
              let match = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)),
              let matchRange = Range(match.range, in: xml) else {
            return nil
        }
        let prefixTag = String(xml[matchRange])
        var result = xml
        if prefixTag.hasSuffix("/>") {
            let opened = String(prefixTag.dropLast(2)) + ">"
            result.replaceSubrange(matchRange, with: "\(opened)\(run)</w:p>")
        } else {
            result.insert(contentsOf: run, at: matchRange.upperBound)
        }
        return result
    }

    private static func replacingQuestionNumber(in xml: String, with number: Int, profile: DocxLayoutProfile = .preserveTemplate) -> String {
        var cleanXml = stripLeadingTabsInStem(xml)
        cleanXml = cleanStemParagraph(cleanXml, profile: profile)

        let halfPts = max(24, profile.fontHalfPoints)
        let (strippedXml, pointsText, detectedSep) = stripQuestionLabel(from: cleanXml)
        let boldLabel = "<w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:b/><w:bCs/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr><w:t xml:space=\"preserve\">Câu \(number)\(pointsText)\(detectedSep) </w:t></w:r>"

        if let inserted = insertingLeadingRun(boldLabel, intoFirstParagraphOf: strippedXml) {
            return inserted
        }
        return "<w:p>\(boldLabel)</w:p>" + strippedXml
    }

    private static func stripChoiceLabel(from xml: String, trueFalse: Bool) -> String {
        guard let regex = Self.tTagCaptureRegex else {
            return xml
        }
        let nsXml = xml as NSString
        let matches = regex.matches(in: xml, range: NSRange(location: 0, length: nsXml.length))
        guard !matches.isEmpty else { return xml }

        var fullText = ""
        var nodeSpans: [(range: NSRange, start: Int, end: Int, val: String)] = []
        for m in matches {
            let valRange = m.range(at: 1)
            let rawVal = unescapeXML(nsXml.substring(with: valRange))
            let start = fullText.utf16.count
            fullText += rawVal
            nodeSpans.append((valRange, start, fullText.utf16.count, rawVal))
        }

        guard let labelRegex = trueFalse ? Self.choiceStripTfRegex : Self.choiceStripMcRegex,
              let mLabel = labelRegex.firstMatch(in: fullText, range: NSRange(location: 0, length: (fullText as NSString).length)) else {
            return xml
        }

        let charsToRemove = mLabel.range.location + mLabel.range.length
        var newXml = xml
        for span in nodeSpans.reversed() {
            guard let swiftRange = Range(span.range, in: newXml) else { continue }
            if span.end <= charsToRemove {
                newXml.replaceSubrange(swiftRange, with: "")
            } else if span.start < charsToRemove && charsToRemove < span.end {
                let sliceIdx = charsToRemove - span.start
                let remVal = (span.val as NSString).substring(from: sliceIdx)
                newXml.replaceSubrange(swiftRange, with: escape(remVal))
            }
        }

        if let emptyRunRegex = Self.emptyTextOnlyRunRegex {
            newXml = emptyRunRegex.stringByReplacingMatches(in: newXml, range: NSRange(location: 0, length: (newXml as NSString).length), withTemplate: "")
        }

        return newXml
    }

    private static func replacingChoiceLabel(in xml: String, label: String, trueFalse: Bool, fontHalfPoints: Int = 24) -> String {
        let halfPts = max(24, fontHalfPoints)
        let suffix = trueFalse ? ")" : "."
        let boldLabel = "<w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:b/><w:bCs/><w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr><w:t xml:space=\"preserve\">\(label)\(suffix) </w:t></w:r>"
        let stripped = stripChoiceLabel(from: xml, trueFalse: trueFalse)
        if let inserted = insertingLeadingRun(boldLabel, intoFirstParagraphOf: stripped) {
            return inserted
        }
        return boldLabel + stripped
    }

    private static func sanitizeDocumentBody(_ xml: String) -> String {
        let body: String
        let prefix: String
        let suffix: String
        if let bodyStart = xml.range(of: "<w:body>")?.upperBound,
           let bodyEnd = xml.range(of: "</w:body>", options: .backwards)?.lowerBound,
           bodyStart <= bodyEnd {
            prefix = String(xml[..<bodyStart])
            body = String(xml[bodyStart..<bodyEnd])
            suffix = String(xml[bodyEnd...])
        } else {
            prefix = ""
            body = xml
            suffix = ""
        }

        guard body.contains("<w:r") else { return xml }
        // Fix top-level body blocks where one or more orphan <w:r> immediately precede a <w:p>
        // (never touch <w:r> nested inside an existing <w:p> or textbox).
        var blocks = topLevelXMLBlocks(in: body)
        var changed = false
        var i = 0
        while i < blocks.count {
            if blocks[i].hasPrefix("<w:r") {
                var j = i + 1
                while j < blocks.count && blocks[j].hasPrefix("<w:r") {
                    j += 1
                }
                if j < blocks.count && blocks[j].hasPrefix("<w:p") {
                    let combinedRuns = blocks[i..<j].joined()
                    var pTag = blocks[j]
                    if let pPrEnd = pTag.range(of: "</w:pPr>") {
                        pTag.insert(contentsOf: combinedRuns, at: pPrEnd.upperBound)
                    } else if let pPrSelf = pTag.range(of: "<w:pPr/>") {
                        pTag.insert(contentsOf: combinedRuns, at: pPrSelf.upperBound)
                    } else if let pOpenRegex = Self.safePOpenRegex,
                              let pOpenMatch = pOpenRegex.firstMatch(in: pTag, range: NSRange(location: 0, length: (pTag as NSString).length)),
                              let pOpen = Range(pOpenMatch.range, in: pTag) {
                        pTag.insert(contentsOf: combinedRuns, at: pOpen.upperBound)
                    } else if pTag.hasPrefix("<w:p") && pTag.hasSuffix("/>") {
                        pTag = "<w:p>\(combinedRuns)</w:p>"
                    }
                    blocks[j] = pTag
                    blocks.removeSubrange(i..<j)
                    changed = true
                    continue
                }
            }
            i += 1
        }
        guard changed else { return xml }
        return prefix + blocks.joined() + suffix
    }

    private static func replaceFirstTextNode(in xml: String, transform: (String) -> String?) -> String {
        guard let regex = Self.tTagWithAttrsCaptureRegex else { return xml }
        let range = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        for match in regex.matches(in: xml, range: range) {
            guard let valueRange = Range(match.range(at: 2), in: xml),
                  let fullMatchRange = Range(match.range, in: xml) else { continue }
            let value = unescapeXML(String(xml[valueRange]))
            guard let replacement = transform(value) else { continue }
            var result = xml
            let escapedVal = escape(replacement)
            let newTag = "<w:t xml:space=\"preserve\">\(escapedVal)</w:t>"
            result.replaceSubrange(fullMatchRange, with: newTag)
            return result
        }
        return xml
    }

    private static func uniquePreservingOrder(_ values: [String]) -> [String] {
        var result: [String] = []
        for value in values where !result.contains(where: { samePart($0, value) }) { result.append(value) }
        return result
    }

    private static func samePart(_ first: String, _ second: String) -> Bool {
        if let firstID = partIdentifier(first), let secondID = partIdentifier(second) { return firstID == secondID }
        return normalizedContent(first) == normalizedContent(second)
    }

    private static func partIdentifier(_ text: String) -> String? {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard let regex = Self.partIdRegex,
              let match = regex.firstMatch(in: folded, range: NSRange(folded.startIndex..<folded.endIndex, in: folded)),
              let range = Range(match.range(at: 1), in: folded) else { return nil }
        let num = String(folded[range]).lowercased()
        switch num {
        case "1": return "i"
        case "2": return "ii"
        case "3": return "iii"
        case "4": return "iv"
        default: return num
        }
    }

    private static func replacingDuration(in text: String, minutes: String) -> String {
        guard let regex = Self.durationValueRegex else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "$1\(minutes)")
    }

    private static func unescapeXML(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
    }

    static func exportTNMakerQRCodes(variants: [MixedVariant], toDirectory dir: URL) throws {
        var chunks: [[MixedVariant]] = []
        var currentChunk: [MixedVariant] = []
        let baseHeaderBytes = "{\"success\":true,\"type\":5}".utf8.count
        var currentBytes = baseHeaderBytes
        let maxQRPayloadBytes = 2200

        for variant in variants {
            let entryBytes = tnMakerVariantEntry(for: variant).utf8.count + 1 // +1 for comma
            if currentChunk.isEmpty || (currentChunk.count < 24 && currentBytes + entryBytes <= maxQRPayloadBytes) {
                currentChunk.append(variant)
                currentBytes += entryBytes
            } else {
                chunks.append(currentChunk)
                currentChunk = [variant]
                currentBytes = baseHeaderBytes + entryBytes
            }
        }
        if !currentChunk.isEmpty {
            chunks.append(currentChunk)
        }

        for (index, chunk) in chunks.enumerated() {
            let json = buildTNMakerJSON(variants: chunk)
            guard let pngData = generateQRCodePNG(from: json) else {
                throw NSError(domain: "MMix", code: 10, userInfo: [NSLocalizedDescriptionKey: "Không thể tạo ảnh mã QR đáp án cho TNMaker."])
            }
            let fileName = chunks.count == 1 ? "QRCode_TNMaker.png" : "QRCode_TNMaker_\(index + 1).png"
            let fileURL = dir.appendingPathComponent(fileName)
            try pngData.write(to: fileURL, options: .atomic)
            // Also write legacy QrCode1.png for compatibility
            let legacyURL = dir.appendingPathComponent("QrCode\(index + 1).png")
            try? pngData.write(to: legacyURL, options: .atomic)
        }
    }

    private static func tnMakerVariantEntry(for variant: MixedVariant) -> String {
        let codeKey = variant.code < 1000 ? String(format: "%03d", variant.code) : String(variant.code)
        let answerString = makeTNMakerAnswerString(variant: variant)
        let escaped = answerString.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(codeKey)\":\"\(escaped)\""
    }

    private static func buildTNMakerJSON(variants: [MixedVariant]) -> String {
        var parts: [String] = [
            "\"success\":true",
            "\"type\":5"
        ]
        parts.append(contentsOf: variants.map { tnMakerVariantEntry(for: $0) })
        return "{" + parts.joined(separator: ",") + "}"
    }

    private static func makeTNMakerAnswerString(variant: MixedVariant) -> String {
        // Part 1: Multiple choice questions
        let p1Questions = variant.questions.filter { $0.type == .multipleChoice }.sorted { $0.number < $1.number }
        let p1Answers = p1Questions.map { q -> String in
            let trimmed = q.answerText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if let first = trimmed.first, ("A"..."D").contains(first) {
                return String(first)
            }
            return "?"
        }.joined()

        // Part 2: True/False questions
        let p2Questions = variant.questions.filter { $0.type == .trueFalse }.sorted { $0.number < $1.number }
        let p2Answers = p2Questions.map { q -> String in
            let answer = q.answerText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let trueLabels = Set(answer.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            let count = q.assertions.isEmpty ? 4 : q.assertions.count
            return (0..<count).map { idx in
                let lbl = label(at: idx, trueFalse: true)
                return trueLabels.contains(lbl) ? "Đ" : "S"
            }.joined()
        }.joined(separator: "_")

        // Part 3: Short answer questions
        let p3Questions = variant.questions.filter { $0.type == .shortAnswer }.sorted { $0.number < $1.number }
        let p3Answers = p3Questions.map { q -> String in
            q.answerText.trimmingCharacters(in: .whitespacesAndNewlines)
        }.joined(separator: "_")

        var segments: [String] = []
        if !p1Answers.isEmpty || !p2Answers.isEmpty || !p3Answers.isEmpty {
            segments.append(p1Answers)
            if !p2Answers.isEmpty || !p3Answers.isEmpty {
                segments.append(p2Answers)
                if !p3Answers.isEmpty {
                    segments.append(p3Answers)
                }
            }
        }
        return segments.joined(separator: "#")
    }

    private static func generateQRCodePNG(from text: String) -> Data? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let ciImage = filter.outputImage else { return nil }
        let scaledImage = ciImage.transformed(by: CGAffineTransform(scaleX: 10.0, y: 10.0))
        guard let cgImage = qrCIContext.createCGImage(scaledImage, from: scaledImage.extent) else { return nil }
        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        return bitmapRep.representation(using: .png, properties: [:])
    }

    static func exportAnswerXLSX(variants: [MixedVariant], to outputURL: URL) throws {
        guard let firstVariant = variants.first else {
            throw NSError(domain: "MMix", code: 7, userInfo: [NSLocalizedDescriptionKey: "Chưa có mã đề để xuất đáp án."])
        }
        let orderedParts = uniquePreservingOrder(firstVariant.questions.map(\.part))
        let questionRows = orderedParts.flatMap { part in
            firstVariant.questions.filter { samePart($0.part, part) }.sorted { $0.number < $1.number }
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MMixAnswers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let sheet = answerWorksheetXML(variants: variants, rows: questionRows)
        let files = [
            "[Content_Types].xml": answerContentTypes,
            "_rels/.rels": answerRootRelationships,
            "xl/workbook.xml": answerWorkbook,
            "xl/_rels/workbook.xml.rels": answerWorkbookRelationships,
            "xl/styles.xml": answerStyles,
            "xl/worksheets/sheet1.xml": sheet
        ]
        for (path, contents) in files {
            let destination = directory.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: destination, options: .atomic)
        }
        try? FileManager.default.removeItem(at: outputURL)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qr", outputURL.path, "."]
        zip.currentDirectoryURL = directory
        zip.standardError = FileHandle.nullDevice
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else {
            throw NSError(domain: "MMix", code: 8, userInfo: [NSLocalizedDescriptionKey: "Không thể tạo file Excel đáp án."])
        }
    }

    private static func answerWorksheetXML(variants: [MixedVariant], rows: [MixedQuestion]) -> String {
        var xmlRows: [String] = []
        let header = ["Phần", "Câu\\Mã Đề"] + variants.map { String($0.code) }
        xmlRows.append(answerRowXML(1, values: header, header: true))
        for (index, row) in rows.enumerated() {
            let answers = variants.map { variant in
                variant.questions.first(where: { samePart($0.part, row.part) && $0.number == row.number }).map(answerValue) ?? ""
            }
            xmlRows.append(answerRowXML(index + 2, values: [row.part, String(row.number)] + answers))
        }
        let finalColumn = excelColumnName(variants.count + 2)
        let lastRow = max(rows.count + 1, 1)
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><dimension ref=\"A1:\(finalColumn)\(lastRow)\"/><sheetViews><sheetView showGridLines=\"1\" workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight=\"18\"/><cols><col min=\"1\" max=\"1\" width=\"12\" customWidth=\"1\"/><col min=\"2\" max=\"2\" width=\"14\" customWidth=\"1\"/><col min=\"3\" max=\"\(variants.count + 2)\" width=\"12\" customWidth=\"1\"/></cols><sheetData>\(xmlRows.joined())</sheetData><autoFilter ref=\"A1:\(finalColumn)\(lastRow)\"/><pageMargins left=\"0.7\" right=\"0.7\" top=\"0.75\" bottom=\"0.75\" header=\"0.3\" footer=\"0.3\"/></worksheet>"
    }

    private static func answerRowXML(_ row: Int, values: [String], header: Bool = false) -> String {
        let cells = values.enumerated().map { index, value in
            let reference = "\(excelColumnName(index + 1))\(row)"
            let style = header ? " s=\"1\"" : ""
            return "<c r=\"\(reference)\" t=\"inlineStr\"\(style)><is><t xml:space=\"preserve\">\(escape(value))</t></is></c>"
        }.joined()
        return "<row r=\"\(row)\">\(cells)</row>"
    }

    private static func answerValue(_ question: MixedQuestion) -> String {
        let answer = question.answerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return "" }
        switch question.type {
        case .multipleChoice:
            return answer.uppercased()
        case .trueFalse:
            let trueLabels = Set(answer.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
            return (0..<question.assertions.count).map { idx in
                trueLabels.contains(label(at: idx, trueFalse: true)) ? "Đ" : "S"
            }.joined()
        case .shortAnswer:
            return answer
        case .essay:
            return ""
        }
    }

    private static func excelColumnName(_ number: Int) -> String {
        var value = number
        var name = ""
        while value > 0 {
            let remainder = (value - 1) % 26
            name = String(UnicodeScalar(65 + remainder)!) + name
            value = (value - 1) / 26
        }
        return name
    }

    private static let answerContentTypes = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/></Types>"
    private static let answerRootRelationships = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"
    private static let answerWorkbook = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><bookViews><workbookView activeTab=\"0\"/></bookViews><sheets><sheet name=\"Đáp án\" sheetId=\"1\" r:id=\"rId1\"/></sheets><calcPr calcMode=\"auto\"/></workbook>"
    private static let answerWorkbookRelationships = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/><Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/></Relationships>"
    private static let answerStyles = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Arial\"/><family val=\"2\"/></font><font><b/><sz val=\"11\"/><name val=\"Arial\"/><family val=\"2\"/></font></fonts><fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills><borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/><xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/></cellXfs><cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>"

    private static func plainVariantBodyXML(_ variant: MixedVariant, info: ExamExportInfo, profile: DocxLayoutProfile) -> String {
        let halfPts = max(24, profile.fontHalfPoints)
        let lineSpacing = max(240, profile.lineSpacing240)
        var paragraphs: [String] = []
        if !info.school.isEmpty {
            paragraphs.append(paragraph(info.school, bold: true, fontHalfPoints: halfPts, beforeTwips: 0, afterTwips: 0, lineSpacing240: lineSpacing))
        }
        if !info.group.isEmpty {
            paragraphs.append(paragraph(info.group, fontHalfPoints: halfPts, beforeTwips: 0, afterTwips: 0, lineSpacing240: lineSpacing))
        }
        paragraphs.append(paragraph(info.title, bold: true, fontHalfPoints: halfPts, beforeTwips: 0, afterTwips: 0, lineSpacing240: lineSpacing))
        paragraphs.append(paragraph("Năm học: \(info.academicYear)", fontHalfPoints: halfPts, beforeTwips: 0, afterTwips: 0, lineSpacing240: lineSpacing))
        let classText = info.grade.isEmpty ? "" : "    Lớp: \(info.grade)"
        paragraphs.append(paragraph("Môn: \(info.subject)\(classText)    Thời gian làm bài: \(info.durationMinutes) phút", fontHalfPoints: halfPts, beforeTwips: 0, afterTwips: 0, lineSpacing240: lineSpacing))
        paragraphs.append(paragraph("Họ và tên: ........................................................    SBD: ....................", fontHalfPoints: halfPts, beforeTwips: 0, afterTwips: 0, lineSpacing240: lineSpacing))
        paragraphs.append(paragraph("MÃ ĐỀ \(variant.code)", bold: true, fontHalfPoints: halfPts, beforeTwips: 20, afterTwips: 40, lineSpacing240: lineSpacing, keepNext: true))
        var currentPart = ""
        for question in variant.questions {
            if question.part != currentPart {
                currentPart = question.part
                paragraphs.append(paragraph(currentPart, bold: true, fontHalfPoints: halfPts, beforeTwips: profile.partHeaderBeforeTwips, afterTwips: profile.partHeaderAfterTwips, lineSpacing240: lineSpacing, keepNext: true))
            }
            let stemLines = question.stem.components(separatedBy: .newlines)
            paragraphs.append(paragraph("Câu \(question.number). \(stemLines.first ?? "")", fontHalfPoints: halfPts, beforeTwips: profile.stemBeforeTwips, afterTwips: profile.stemAfterTwips, lineSpacing240: lineSpacing))
            for extraLine in stemLines.dropFirst() where !extraLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                paragraphs.append(paragraph(extraLine, fontHalfPoints: halfPts, beforeTwips: profile.stemBeforeTwips, afterTwips: profile.stemAfterTwips, lineSpacing240: lineSpacing))
            }
            if question.type == .multipleChoice {
                paragraphs += question.options.map { paragraph($0, fontHalfPoints: halfPts, beforeTwips: profile.optionBeforeTwips, afterTwips: profile.optionAfterTwips, lineSpacing240: lineSpacing) }
            }
            if question.type == .trueFalse {
                paragraphs += question.assertions.map { paragraph($0, fontHalfPoints: halfPts, beforeTwips: profile.optionBeforeTwips, afterTwips: profile.optionAfterTwips, lineSpacing240: lineSpacing) }
            }
            if question.type == .shortAnswer {
                paragraphs.append(paragraph("", fontHalfPoints: halfPts, beforeTwips: 0, afterTwips: profile.optionAfterTwips, lineSpacing240: lineSpacing))
            }
        }
        paragraphs.append(paragraph("- HẾT -", bold: true, fontHalfPoints: halfPts, beforeTwips: 40, afterTwips: 0, lineSpacing240: lineSpacing, centered: true))
        return paragraphs.joined()
    }

    private static func documentXML(variants: [MixedVariant], info: ExamExportInfo, profile: DocxLayoutProfile = .standard13pt) -> String {
        let a4SectPrBody = "<w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"\(profile.marginTopTwips)\" w:right=\"\(profile.marginRightTwips)\" w:bottom=\"\(profile.marginBottomTwips)\" w:left=\"\(profile.marginLeftTwips)\" w:header=\"\(profile.headerTwips)\" w:footer=\"\(profile.footerTwips)\" w:gutter=\"0\"/><w:pgNumType w:fmt=\"decimal\" w:start=\"1\"/>"
        let breakSection = "<w:p><w:pPr><w:sectPr><w:type w:val=\"nextPage\"/>\(a4SectPrBody)</w:sectPr></w:pPr></w:p>"
        var chunks: [String] = []
        for (variantIndex, variant) in variants.enumerated() {
            if variantIndex > 0 {
                chunks.append(breakSection)
            }
            chunks.append(plainVariantBodyXML(variant, info: info, profile: profile))
        }
        let finalType = variants.count > 1 ? "<w:type w:val=\"nextPage\"/>" : ""
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>\(chunks.joined())<w:sectPr>\(finalType)\(a4SectPrBody)</w:sectPr></w:body></w:document>"
    }

    private static func paragraph(
        _ text: String,
        bold: Bool = false,
        fontHalfPoints: Int = 26,
        beforeTwips: Int = 40,
        afterTwips: Int = 20,
        lineSpacing240: Int = 240,
        keepNext: Bool = false,
        centered: Bool = false
    ) -> String {
        let halfPts = max(24, fontHalfPoints)
        let line = max(240, lineSpacing240)
        let keepTag = keepNext ? "<w:keepNext/>" : ""
        let jcTag = centered ? "<w:jc w:val=\"center\"/>" : ""
        let pPr = "<w:pPr>\(keepTag)<w:spacing w:before=\"\(beforeTwips)\" w:after=\"\(afterTwips)\" w:line=\"\(line)\" w:lineRule=\"auto\"/>\(jcTag)</w:pPr>"
        let font = "<w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/>"
        let boldTag = bold ? "<w:b/><w:bCs/>" : ""
        let rPr = "<w:rPr>\(font)\(boldTag)<w:sz w:val=\"\(halfPts)\"/><w:szCs w:val=\"\(halfPts)\"/></w:rPr>"
        return "<w:p>\(pPr)<w:r>\(rPr)<w:t xml:space=\"preserve\">\(escape(text))</w:t></w:r></w:p>"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let contentTypes = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/></Types>"
    private static let rootRelationships = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>"
    private static let documentRelationships = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"></Relationships>"

    @MainActor
    private static func showError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.runModal()
    }
}
