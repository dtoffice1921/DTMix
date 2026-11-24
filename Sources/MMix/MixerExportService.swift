import Foundation
import AppKit
import UniformTypeIdentifiers
import CoreImage

struct ExamExportInfo {
    var title: String = "ĐỀ KIỂM TRA"
    var school: String = ""
    var group: String = ""
    var subject: String = "Vật lí"
    var grade: String = ""
    var academicYear: String = "2026 – 2027"
    var durationMinutes: String = "45"
}

@MainActor
enum MixerExportService {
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

    static func chooseAndExportPackage(
        variants: [MixedVariant],
        sourceName: String,
        sourceURL: URL? = nil,
        info: ExamExportInfo = ExamExportInfo(),
        asZip: Bool,
        onSuccess: ((URL) -> Void)? = nil
    ) {
        let fm = FileManager.default
        let baseName = URL(fileURLWithPath: sourceName).deletingPathExtension().lastPathComponent
        let cleanBase = baseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "DeThi" : baseName

        if asZip {
            let panel = NSSavePanel()
            panel.title = "Xuất gói đề thi TNMaker (File ZIP)"
            panel.nameFieldStringValue = "TNMaker.zip"
            panel.allowedContentTypes = [UTType.zip]
            guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

            do {
                let stagingDir = fm.temporaryDirectory.appendingPathComponent("MMixPackage-\(UUID().uuidString)")
                try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

                let access = sourceURL?.startAccessingSecurityScopedResource() ?? false
                defer { if access { sourceURL?.stopAccessingSecurityScopedResource() } }

                // 1. Export each variant to its own separate .docx file
                if let sourceURL {
                    for variant in variants {
                        let codeStr = variant.code < 1000 ? String(format: "%03d", variant.code) : String(variant.code)
                        let docxURL = stagingDir.appendingPathComponent("Mã đề \(codeStr).docx")
                        try exportTemplateDocx(sourceURL: sourceURL, variants: [variant], info: info, to: docxURL)
                    }
                } else {
                    for variant in variants {
                        let codeStr = variant.code < 1000 ? String(format: "%03d", variant.code) : String(variant.code)
                        let docxURL = stagingDir.appendingPathComponent("Mã đề \(codeStr).docx")
                        try exportDocx(variants: [variant], info: info, to: docxURL)
                    }
                }

                // 1b. Export Đề gộp tất cả các mã đề.docx
                let combinedURL = stagingDir.appendingPathComponent("Đề gộp tất cả các mã đề.docx")
                if let sourceURL {
                    try exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: info, to: combinedURL)
                } else {
                    try exportDocx(variants: variants, info: info, to: combinedURL)
                }

                // 2. Export Đáp án.xlsx
                let answersURL = stagingDir.appendingPathComponent("Đáp án.xlsx")
                try exportAnswerXLSX(variants: variants, to: answersURL)

                // 3. Export TNMaker QR Codes (QrCode1.png, ...)
                try exportTNMakerQRCodes(variants: variants, toDirectory: stagingDir)

                // 4. Zip into destinationURL
                try? fm.removeItem(at: destinationURL)
                let zip = Process()
                zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                zip.arguments = ["-c", "-k", "--sequesterRsrc", stagingDir.path, destinationURL.path]
                try zip.run()
                zip.waitUntilExit()
                try? fm.removeItem(at: stagingDir)

                guard zip.terminationStatus == 0 else {
                    throw NSError(domain: "MMix", code: 9, userInfo: [NSLocalizedDescriptionKey: "Không thể tạo file nén .zip cho gói đề thi."])
                }

                onSuccess?(destinationURL)
            } catch {
                showError(error)
            }
        } else {
            let panel = NSOpenPanel()
            panel.title = "Chọn thư mục lưu gói đề thi"
            panel.prompt = "Lưu gói đề vào đây"
            panel.message = "Chọn thư mục bạn muốn lưu (MMix sẽ tạo thư mục con chứa các file đề Word, đáp án Excel và mã QR TNMaker)"
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true

            guard panel.runModal() == .OK, let parentDir = panel.url else { return }

            do {
                let timestamp = Int(Date().timeIntervalSince1970 * 1000)
                let folderName = "\(cleanBase)_\(timestamp)"
                let targetDir = parentDir.appendingPathComponent(folderName, isDirectory: true)
                try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)

                // 1. Export each variant to its own separate .docx file
                if let sourceURL {
                    let access = sourceURL.startAccessingSecurityScopedResource()
                    defer { if access { sourceURL.stopAccessingSecurityScopedResource() } }
                    for variant in variants {
                        let codeStr = variant.code < 1000 ? String(format: "%03d", variant.code) : String(variant.code)
                        let docxURL = targetDir.appendingPathComponent("Mã đề \(codeStr).docx")
                        try exportTemplateDocx(sourceURL: sourceURL, variants: [variant], info: info, to: docxURL)
                    }
                } else {
                    for variant in variants {
                        let codeStr = variant.code < 1000 ? String(format: "%03d", variant.code) : String(variant.code)
                        let docxURL = targetDir.appendingPathComponent("Mã đề \(codeStr).docx")
                        try exportDocx(variants: [variant], info: info, to: docxURL)
                    }
                }

                // 1b. Export Đề gộp tất cả các mã đề.docx
                let combinedURL = targetDir.appendingPathComponent("Đề gộp tất cả các mã đề.docx")
                if let sourceURL {
                    try exportTemplateDocx(sourceURL: sourceURL, variants: variants, info: info, to: combinedURL)
                } else {
                    try exportDocx(variants: variants, info: info, to: combinedURL)
                }

                // 2. Export Đáp án.xlsx
                let answersURL = targetDir.appendingPathComponent("Đáp án.xlsx")
                try exportAnswerXLSX(variants: variants, to: answersURL)

                // 3. Export TNMaker QR Codes (QrCode1.png, ...)
                try exportTNMakerQRCodes(variants: variants, toDirectory: targetDir)

                onSuccess?(targetDir)
            } catch {
                showError(error)
            }
        }
    }

    static func exportDocx(variants: [MixedVariant], info: ExamExportInfo, to outputURL: URL) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("MMixExport-\(UUID().uuidString)")
        try fm.createDirectory(at: dir.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("word/_rels"), withIntermediateDirectories: true)
        let files = [
            "[Content_Types].xml": contentTypes,
            "_rels/.rels": rootRelationships,
            "word/document.xml": documentXML(variants: variants, info: info),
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
        try zip.run(); zip.waitUntilExit()
        try? fm.removeItem(at: dir)
        guard zip.terminationStatus == 0 else { throw NSError(domain: "MMix", code: 1, userInfo: [NSLocalizedDescriptionKey: "Không thể tạo file Word."]) }
    }

    static func exportTemplateDocx(sourceURL: URL, variants: [MixedVariant], info: ExamExportInfo, to outputURL: URL) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("MMixTemplateExport-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-q", sourceURL.path, "-d", dir.path]
        try unzip.run(); unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw NSError(domain: "MMix", code: 2, userInfo: [NSLocalizedDescriptionKey: "Không thể mở file Word mẫu."]) }

        let documentURL = dir.appendingPathComponent("word/document.xml")
        let original = try String(contentsOf: documentURL, encoding: .utf8)
        guard let bodyStart = original.range(of: "<w:body>"), let sectionStart = original.range(of: "<w:sectPr", range: bodyStart.upperBound..<original.endIndex), let bodyEnd = original.range(of: "</w:body>", range: sectionStart.lowerBound..<original.endIndex) else {
            throw NSError(domain: "MMix", code: 3, userInfo: [NSLocalizedDescriptionKey: "File Word mẫu không có phần nội dung hợp lệ."])
        }
        let prefix = String(original[..<bodyStart.upperBound])
        let body = String(original[bodyStart.upperBound..<sectionStart.lowerBound])
        guard let originalSectionEnd = sectionEnd(in: original, startingAt: sectionStart.lowerBound) else {
            throw NSError(domain: "MMix", code: 6, userInfo: [NSLocalizedDescriptionKey: "Không đọc được cấu hình trang của file Word mẫu."])
        }
        let originalSection = String(original[sectionStart.lowerBound..<originalSectionEnd])
        let footerTabPosition = rightTextMargin(in: originalSection)
        let codes = variants.isEmpty ? [1201] : variants.map(\.code)
        let relationshipsURL = dir.appendingPathComponent("word/_rels/document.xml.rels")
        let relationshipsXML = try String(contentsOf: relationshipsURL, encoding: .utf8)
        let templatePages = detectDocumentPageCount(in: dir)
        var footerTarget = "footer1.xml"
        var footerIDToRemove: String? = nil
        if let footer = footerRelationship(in: relationshipsXML) {
            footerTarget = footer.target
            footerIDToRemove = footer.id
        }
        let originalFooterURL = dir.appendingPathComponent("word", isDirectory: true).appendingPathComponent(footerTarget).standardizedFileURL
        let originalFooter = (try? String(contentsOf: originalFooterURL, encoding: .utf8)) ?? ""
        var nextRelationshipNumber = maxRelationshipNumber(in: relationshipsXML) + 1
        var footerEntries: [(code: Int, relationshipID: String, fileName: String)] = []
        var headerEntries: [(code: Int, relationshipID: String, fileName: String)] = []
        var additionalRelationships = ""
        for (index, code) in codes.enumerated() {
            let relationshipID = "rId\(nextRelationshipNumber)"
            nextRelationshipNumber += 1
            let fileName = "footer_mmix_\(UUID().uuidString.prefix(8))_\(index + 1).xml"
            footerEntries.append((code, relationshipID, fileName))
            additionalRelationships += "<Relationship Id=\"\(relationshipID)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer\" Target=\"\(fileName)\"/>"
            let footerXML = normalizeTypography(in: cleanExamFormatting(in: replacingPageFooter(in: originalFooter, code: code, rightTabPosition: footerTabPosition, pageCount: templatePages)))
            try Data(footerXML.utf8).write(to: dir.appendingPathComponent("word/\(fileName)"), options: .atomic)
            let originalFooterRels = dir.appendingPathComponent("word/_rels/\(URL(fileURLWithPath: footerTarget).lastPathComponent).rels")
            if FileManager.default.fileExists(atPath: originalFooterRels.path) {
                let copyTo = dir.appendingPathComponent("word/_rels/\(fileName).rels")
                try? FileManager.default.removeItem(at: copyTo)
                try FileManager.default.copyItem(at: originalFooterRels, to: copyTo)
            }

            // The first-page header holds ordinary editable text for the total;
            // the footer retains Word's live PAGE and SECTIONPAGES fields.
            let headerRelationshipID = "rId\(nextRelationshipNumber)"
            nextRelationshipNumber += 1
            let headerFileName = "header_mmix_\(UUID().uuidString.prefix(8))_\(index + 1).xml"
            headerEntries.append((code, headerRelationshipID, headerFileName))
            additionalRelationships += "<Relationship Id=\"\(headerRelationshipID)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/header\" Target=\"\(headerFileName)\"/>"
            let headerXML = blankFirstPageHeader()
            try Data(headerXML.utf8).write(to: dir.appendingPathComponent("word/\(headerFileName)"), options: .atomic)
        }
        var updatedRelationships = relationshipsXML.replacingOccurrences(of: "</Relationships>", with: additionalRelationships + "</Relationships>")
        if let idToRemove = footerIDToRemove {
            updatedRelationships = removingRelationship(id: idToRemove, from: updatedRelationships)
        }
        try Data(updatedRelationships.utf8).write(to: relationshipsURL, options: .atomic)
        let contentTypesURL = dir.appendingPathComponent("[Content_Types].xml")
        try removeFooterContentType(from: contentTypesURL, fileName: URL(fileURLWithPath: footerTarget).lastPathComponent)
        try addFooterContentTypes(to: contentTypesURL, fileNames: footerEntries.map { $0.fileName })
        try addHeaderContentTypes(to: contentTypesURL, fileNames: headerEntries.map { $0.fileName })
        try? fm.removeItem(at: originalFooterURL)
        try? fm.removeItem(at: dir.appendingPathComponent("word/_rels/\(URL(fileURLWithPath: footerTarget).lastPathComponent).rels"))
        try disableUpdateFieldsPrompt(in: dir.appendingPathComponent("word/settings.xml"))

        var combined = ""
        for (index, code) in codes.enumerated() {
            if index > 0 {
                let previousFooter = footerEntries[index - 1]
                let previousHeader = headerEntries[index - 1]
                combined += sectionBreak(from: originalSection, footerID: previousFooter.relationshipID, headerID: previousHeader.relationshipID)
            }
            let variant = variants.first(where: { $0.code == code })
            combined += ensureBodyExamPageCount(in: renderTemplateBody(body, variant: variant, info: info, code: code, pageCount: templatePages), pageCount: templatePages)
        }
        let lastFooter = footerEntries.last?.relationshipID ?? (footerIDToRemove ?? "rIdFooterDefault")
        let lastHeader = headerEntries.last?.relationshipID
        let finalSection = sectionProperties(originalSection, footerID: lastFooter, headerID: lastHeader, startsAtOne: true)
        let finalSuffix = finalSection + String(original[bodyEnd.lowerBound...])
        let sanitizedXML = sanitizeDocumentBody(prefix + combined + finalSuffix)
        try Data(sanitizedXML.utf8).write(to: documentURL, options: .atomic)

        let totalPagesForDoc = variants.count <= 1 ? templatePages : templatePages * variants.count
        updateAppXmlPages(in: dir.appendingPathComponent("docProps/app.xml"), pageCount: totalPagesForDoc)
        try? fm.removeItem(at: outputURL)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-qr", outputURL.path, "."]
        zip.currentDirectoryURL = dir
        try zip.run(); zip.waitUntilExit()
        try? fm.removeItem(at: dir)
        guard zip.terminationStatus == 0 else { throw NSError(domain: "MMix", code: 4, userInfo: [NSLocalizedDescriptionKey: "Không thể đóng gói file Word mẫu."]) }
    }

    private static func replaceExamCode(in text: String, code: Int) -> String {
        guard let regex = try? NSRegularExpression(pattern: "Mã đề\\s+\\d+") else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "Mã đề \(code)")
    }

    private static func sectionEnd(in xml: String, startingAt start: String.Index) -> String.Index? {
        guard let close = xml.range(of: "</w:sectPr>", range: start..<xml.endIndex) else { return nil }
        return close.upperBound
    }

    private static func footerRelationship(in relationships: String) -> (id: String, target: String)? {
        guard let tagRegex = try? NSRegularExpression(pattern: "<Relationship\\b(?=[^>]*Type=\"[^\"]*/footer\")[^>]*/>", options: [.dotMatchesLineSeparators]),
              let tagRange = tagRegex.firstMatch(in: relationships, range: NSRange(relationships.startIndex..<relationships.endIndex, in: relationships)).flatMap({ Range($0.range, in: relationships) }) else { return nil }
        let tag = String(relationships[tagRange])
        func attribute(_ name: String) -> String? {
            guard let regex = try? NSRegularExpression(pattern: "\\b\(name)=\"([^\"]+)\""),
                  let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..<tag.endIndex, in: tag)),
                  let valueRange = Range(match.range(at: 1), in: tag) else { return nil }
            return String(tag[valueRange])
        }
        guard let id = attribute("Id"), let target = attribute("Target") else { return nil }
        return (id, target)
    }

    private static func maxRelationshipNumber(in xml: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: "\\bId=\"rId(\\d+)\"") else { return 0 }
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
        let pattern = "<w:updateFields\\b[^>]*/>"
        if let regex = try? NSRegularExpression(pattern: pattern) {
            xml = regex.stringByReplacingMatches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml), withTemplate: "")
        }
        try Data(xml.utf8).write(to: url, options: .atomic)
    }

    private static func sectionProperties(_ original: String, footerID: String, headerID: String? = nil, startsAtOne: Bool, nextPage: Bool = false) -> String {
        var sectPrAttrs = ""
        if let sectOpenMatch = original.range(of: #"<w:sectPr\b([^>]*)>"#, options: .regularExpression) {
            let openTag = String(original[sectOpenMatch])
            if let attrRange = openTag.range(of: #"(?<=<w:sectPr)\s*[^>]*?(?=>)"#, options: .regularExpression) {
                sectPrAttrs = String(openTag[attrRange]).trimmingCharacters(in: .whitespaces)
            }
        }
        let sectOpen = sectPrAttrs.isEmpty ? "<w:sectPr>" : "<w:sectPr \(sectPrAttrs)>"

        var headerRefs: [String] = []
        if let headerID {
            headerRefs.append("<w:headerReference w:type=\"first\" r:id=\"\(headerID)\"/>")
        }
        let footerRefs: [String] = [
            "<w:footerReference w:type=\"first\" r:id=\"\(footerID)\"/>",
            "<w:footerReference w:type=\"default\" r:id=\"\(footerID)\"/>"
        ]

        var typeTag = ""
        if nextPage {
            typeTag = "<w:type w:val=\"nextPage\"/>"
        } else if let typeMatch = original.range(of: #"<w:type\b[^>]*/>"#, options: .regularExpression) {
            typeTag = String(original[typeMatch])
        }

        var pgSzTag = "<w:pgSz w:w=\"12240\" w:h=\"15840\"/>"
        if let pgSzMatch = original.range(of: #"<w:pgSz\b[^>]*/>"#, options: .regularExpression) {
            pgSzTag = String(original[pgSzMatch])
        }

        let pgMarTag = "<w:pgMar w:top=\"1134\" w:right=\"1134\" w:bottom=\"1134\" w:left=\"1134\" w:header=\"709\" w:footer=\"709\" w:gutter=\"0\"/>"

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
        if !pgNumTypeTag.isEmpty { elements.append(pgNumTypeTag) }
        elements.append(colsTag)
        if !titlePgTag.isEmpty { elements.append(titlePgTag) }
        elements.append(docGridTag)

        return "\(sectOpen)\(elements.joined())</w:sectPr>"
    }

    private static func sectionBreak(from original: String, footerID: String, headerID: String) -> String {
        let properties = sectionProperties(original, footerID: footerID, headerID: headerID, startsAtOne: true, nextPage: true)
        return "<w:p><w:pPr>\(properties)</w:pPr></w:p>"
    }

    private static func detectDocumentPageCount(in dir: URL) -> Int {
        return 4
    }

    private static func updateAppXmlPages(in url: URL, pageCount: Int) {
        guard FileManager.default.fileExists(atPath: url.path),
              var xml = try? String(contentsOf: url, encoding: .utf8) else { return }
        if let regex = try? NSRegularExpression(pattern: "<Pages>\\d+</Pages>") {
            xml = regex.stringByReplacingMatches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml), withTemplate: "<Pages>4</Pages>")
            try? Data(xml.utf8).write(to: url, options: .atomic)
        }
    }

    /// Ensures the page-count line "(Đề thi có 4 trang)" is present.
    private static func ensureBodyExamPageCount(in xml: String, pageCount: Int = 4) -> String {
        let pageCountRun = "<w:r><w:rPr><w:i/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>(Đề thi có 4 trang)</w:t></w:r>"

        if let marker = xml.range(of: "(Đề thi có") {
            let prefixRange = NSRange(xml.startIndex..<marker.lowerBound, in: xml)
            if let runRegex = try? NSRegularExpression(pattern: "<w:r(?:\\s[^>]*)?>"),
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

        let dashPattern = #"(<w:r\b[^>]*>(?:(?!</w:r>).)*<w:t(?:\s[^>]*)?>[\s\-–—_]{3,}[\s\-–—_]*</w:t>(?:(?!</w:r>).)*</w:r>)"#
        if let dashRegex = try? NSRegularExpression(pattern: dashPattern, options: [.dotMatchesLineSeparators]),
           let match = dashRegex.firstMatch(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)),
           let dashRange = Range(match.range, in: xml) {
            var result = xml
            let insertion = "<w:r><w:br/></w:r>" + pageCountRun
            result.insert(contentsOf: insertion, at: dashRange.upperBound)
            return result
        }

        return xml
    }

    private static func blankFirstPageHeader() -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:hdr xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:p/></w:hdr>"
    }

    private static func replacingPageFooter(in footer: String, code: Int, rightTabPosition: Int, pageCount: Int = 4) -> String {
        let folded = footer.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard folded.contains("ma de"), (folded.contains("instrtext") || folded.contains("fldsimple")), folded.contains("page") else {
            return generatedFooter(code: code, rightTabPosition: rightTabPosition, pageCount: pageCount)
        }
        var withCode = replaceExamCode(in: footer, code: code)
        withCode = withCode.replacingOccurrences(of: "NUMPAGES", with: "SECTIONPAGES")
        if let fldSimpleRegex = try? NSRegularExpression(pattern: "(<w:fldSimple\\b[^>]*w:instr=\"SECTIONPAGES\"[^>]*>.*?<w:t[^>]*>)(.*?)(</w:t>.*?</w:fldSimple>)", options: [.dotMatchesLineSeparators]) {
            withCode = fldSimpleRegex.stringByReplacingMatches(in: withCode, range: NSRange(withCode.startIndex..<withCode.endIndex, in: withCode), withTemplate: "$1\(pageCount)$3")
        }
        return movingRightTab(in: withCode, to: rightTabPosition)
    }

    private static func rightTextMargin(in section: String) -> Int {
        func attribute(_ name: String, in tag: String) -> Int? {
            guard let regex = try? NSRegularExpression(pattern: "\\b\(NSRegularExpression.escapedPattern(for: name))=\"(\\d+)\""),
                  let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..<tag.endIndex, in: tag)),
                  let valueRange = Range(match.range(at: 1), in: tag) else { return nil }
            return Int(tag[valueRange])
        }
        func tag(_ pattern: String) -> String? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: section, range: NSRange(section.startIndex..<section.endIndex, in: section)),
                  let range = Range(match.range, in: section) else { return nil }
            return String(section[range])
        }
        let pageSize = tag("<w:pgSz\\b[^>]*/>")
        let pageMargins = tag("<w:pgMar\\b[^>]*/>")
        let width = pageSize.flatMap { attribute("w:w", in: $0) } ?? 12240
        let left = pageMargins.flatMap { attribute("w:left", in: $0) } ?? 1134
        let right = pageMargins.flatMap { attribute("w:right", in: $0) } ?? 1134
        let gutter = pageMargins.flatMap { attribute("w:gutter", in: $0) } ?? 0
        return max(1000, width - left - right - gutter)
    }

    private static func movingRightTab(in footer: String, to position: Int) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<w:tab\\b(?=[^>]*w:val=\"right\")[^>]*/>") else { return footer }
        let matches = regex.matches(in: footer, range: NSRange(footer.startIndex..<footer.endIndex, in: footer)).reversed()
        var result = footer
        for match in matches {
            guard let range = Range(match.range, in: result) else { continue }
            var tab = String(result[range])
            if let positionRegex = try? NSRegularExpression(pattern: "w:pos=\"\\d+\""),
               positionRegex.firstMatch(in: tab, range: NSRange(tab.startIndex..<tab.endIndex, in: tab)) != nil {
                tab = positionRegex.stringByReplacingMatches(in: tab, range: NSRange(tab.startIndex..<tab.endIndex, in: tab), withTemplate: "w:pos=\"\(position)\"")
            } else {
                if let close = tab.range(of: "/>"), !tab.contains("w:pos=") {
                    tab.insert(contentsOf: " w:pos=\"\(position)\"", at: close.lowerBound)
                }
            }
            result.replaceSubrange(range, with: tab)
        }
        return result
    }

    private static func replacingHeaderFields(in xml: String, info: ExamExportInfo, code: Int) -> String {
        let pattern = #"<w:t\b([^>]*)>(.*?)</w:t>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return resizeStudentInfoTable(in: replaceExamCode(in: xml, code: code))
        }
        let nsRange = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        var result = xml
        for match in regex.matches(in: xml, range: nsRange).reversed() {
            guard let valueRange = Range(match.range(at: 2), in: result) else { continue }
            let raw = String(result[valueRange])
            let decoded = unescapeXML(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            var replacement: String?
            let normalized = decoded.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            if normalized.hasPrefix("truong"), !info.school.isEmpty {
                replacement = info.school
            } else if normalized.hasPrefix("to "), !info.group.isEmpty {
                replacement = info.group
            } else if normalized.hasPrefix("nam hoc"), !info.academicYear.isEmpty {
                replacement = "NĂM HỌC \(info.academicYear)"
            } else if normalized.hasPrefix("mon:"), !info.subject.isEmpty {
                let subjectHasGrade = !info.grade.isEmpty && info.subject.range(of: "\\b\(NSRegularExpression.escapedPattern(for: info.grade))\\s*$", options: [.regularExpression, .caseInsensitive]) != nil
                let grade = info.grade.isEmpty || subjectHasGrade ? "" : " \(info.grade)"
                replacement = "MÔN: \(info.subject)\(grade)"
            } else if normalized.hasPrefix("thoi gian lam bai:"), !info.durationMinutes.isEmpty {
                replacement = replacingDuration(in: decoded, minutes: info.durationMinutes)
            } else if normalized.hasPrefix("de kiem tra"), !info.title.isEmpty {
                replacement = info.title
            } else if normalized.hasPrefix("so bao danh") {
                replacement = abbreviatingStudentNumberLabel(in: decoded)
            } else if normalized.hasPrefix("ma de") {
                replacement = "Mã đề \(code)"
            }
            if let replacement, let updatedRange = Range(match.range(at: 2), in: result) {
                result.replaceSubrange(updatedRange, with: escape(replacement))
            }
        }
        let updatedText = replaceExamCode(in: result, code: code)
            .replacingOccurrences(of: "PHÚT", with: "phút")
            .replacingOccurrences(of: "Phút", with: "phút")
        return resizeStudentInfoTable(in: updatedText)
    }

    private static func abbreviatingStudentNumberLabel(in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(?i)Số\\s*báo\\s*danh") else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text), withTemplate: "SBD")
    }

    /// Gives the student-number cell enough room to keep its label and dots on one line.
    private static func resizeStudentInfoTable(in xml: String) -> String {
        guard let tableRegex = try? NSRegularExpression(pattern: "<w:tbl\\b.*?</w:tbl>", options: [.dotMatchesLineSeparators]) else { return xml }
        var result = xml
        let tables = tableRegex.matches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)).reversed()
        for match in tables {
            guard let tableRange = Range(match.range, in: result) else { continue }
            var table = String(result[tableRange])
            let tableText = visibleText(in: table).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            guard tableText.contains("so bao danh") || tableText.contains("sbd"),
                  let gridRange = table.range(of: "<w:tblGrid>"),
                  let gridEnd = table.range(of: "</w:tblGrid>", range: gridRange.lowerBound..<table.endIndex) else { continue }
            let gridContentsRange = gridRange.upperBound..<gridEnd.lowerBound
            let gridContents = String(table[gridContentsRange])
            guard let gridColRegex = try? NSRegularExpression(pattern: "<w:gridCol\\b[^>]*/>"),
                  let widthRegex = try? NSRegularExpression(pattern: "w:w=\"(\\d+)\""),
                  let rowRegex = try? NSRegularExpression(pattern: "<w:tr\\b.*?</w:tr>", options: [.dotMatchesLineSeparators]) else { continue }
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

            func updatingTags(_ source: String, pattern: String, widths: [Int]) -> String {
                guard let regex = try? NSRegularExpression(pattern: pattern),
                      let attrRegex = try? NSRegularExpression(pattern: "w:w=\"\\d+\"") else { return source }
                var output = source
                let matches = regex.matches(in: source, range: NSRange(source.startIndex..<source.endIndex, in: source)).prefix(widths.count).enumerated().reversed()
                for (index, match) in matches {
                    guard let range = Range(match.range, in: output) else { continue }
                    let tag = String(output[range])
                    let updatedTag = attrRegex.stringByReplacingMatches(in: tag, range: NSRange(tag.startIndex..<tag.endIndex, in: tag), withTemplate: "w:w=\"\(widths[index])\"")
                    output.replaceSubrange(range, with: updatedTag)
                }
                return output
            }

            let updatedGrid = updatingTags(gridContents, pattern: "<w:gridCol\\b[^>]*/>", widths: newWidths)
            table.replaceSubrange(gridContentsRange, with: updatedGrid)
            guard let studentRowMatch = rowRegex.matches(in: table, range: NSRange(table.startIndex..<table.endIndex, in: table)).first(where: { rowMatch in
                guard let range = Range(rowMatch.range, in: table) else { return false }
                return visibleText(in: String(table[range])).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains("so bao danh")
            }), let studentRowRange = Range(studentRowMatch.range, in: table) else { continue }
            let studentRow = String(table[studentRowRange])
            let adjustedRow = lengtheningStudentNumberDots(in: updatingTags(studentRow, pattern: "<w:tcW\\b[^>]*/>", widths: newWidths))
            table.replaceSubrange(studentRowRange, with: adjustedRow)
            result.replaceSubrange(tableRange, with: table)
        }
        return result
    }

    private static func lengtheningStudentNumberDots(in row: String) -> String {
        guard let cellRegex = try? NSRegularExpression(pattern: "<w:tc\\b.*?</w:tc>", options: [.dotMatchesLineSeparators]),
              let textRegex = try? NSRegularExpression(pattern: "<w:t\\b[^>]*>.*?</w:t>", options: [.dotMatchesLineSeparators]),
              let dotsRegex = try? NSRegularExpression(pattern: "\\.{3,}") else { return row }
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

    static func renderTemplateBody(_ body: String, variant: MixedVariant?, info: ExamExportInfo, code: Int, pageCount: Int = 4) -> String {
        guard let variant else {
            return appendingEndMarker(to: resizeStudentInfoTable(in: normalizeTypography(in: cleanExamFormatting(in: ensureExamHeader(in: replacingHeaderFields(in: body, info: info, code: code), info: info, code: code, pageCount: pageCount)))))
        }
        let template = parseTemplateBody(body)
        guard template.parts.contains(where: { !$0.questions.isEmpty }) else {
            return appendingEndMarker(to: resizeStudentInfoTable(in: normalizeTypography(in: cleanExamFormatting(in: ensureExamHeader(in: replacingHeaderFields(in: body, info: info, code: code), info: info, code: code, pageCount: pageCount)))))
        }

        let variantPartOrder = uniquePreservingOrder(variant.questions.map(\.part))
        let orderedParts = variantPartOrder.compactMap { name in template.parts.first(where: { samePart($0.name, name) }) }
            + template.parts.filter { part in !variantPartOrder.contains(where: { samePart($0, part.name) }) }
        var chunks = template.leadingBlocks
        for part in orderedParts {
            chunks.append(contentsOf: part.leadingBlocks)
            let mapped = variant.questions.filter { samePart($0.part, part.name) }
            let selectedQuestions = mapped.isEmpty ? part.questions.map { MixedQuestion(sourceNumber: $0.sourceNumber, number: $0.sourceNumber, part: part.name, type: .multipleChoice, stem: "", options: [], assertions: [], answerText: "") } : mapped
            for mixedQuestion in selectedQuestions {
                guard let source = part.questions.first(where: { $0.sourceNumber == mixedQuestion.sourceNumber })
                    ?? (part.questions.indices.contains(mixedQuestion.sourceNumber - 1) ? part.questions[mixedQuestion.sourceNumber - 1] : nil)
                    ?? (part.questions.indices.contains(mixedQuestion.number - 1) ? part.questions[mixedQuestion.number - 1] : nil)
                    ?? part.questions.first else { continue }
                chunks.append(contentsOf: renderQuestion(source, mixed: mixedQuestion))
            }
        }
        let xml = removingTrailingPageBreakParagraphs(in: chunks.joined())
        return appendingEndMarker(to: resizeStudentInfoTable(in: normalizeTypography(in: cleanExamFormatting(in: ensureExamHeader(in: replacingHeaderFields(in: xml, info: info, code: code), info: info, code: code, pageCount: pageCount)))))
    }

    /// Some exam templates end with a manual page-break paragraph. Once variants
    /// are concatenated into independent sections, that trailing break creates
    /// a mostly blank extra page before the end marker for every exam code.
    private static func removingTrailingPageBreakParagraphs(in xml: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"<w:p\b[^>]*>(?:(?!</w:p>).)*<w:br\b(?=[^>]*w:type="page")[^>]*/>(?:(?!</w:p>).)*</w:p>\s*$"#,
            options: [.dotMatchesLineSeparators]
        ) else { return xml }
        var result = xml
        while let match = regex.firstMatch(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result)),
              let range = Range(match.range, in: result) {
            let paragraph = String(result[range])
            guard visibleText(in: paragraph).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { break }
            result.removeSubrange(range)
        }
        return result
    }

    private static func appendingEndMarker(to xml: String) -> String {
        let normalized = visibleText(in: xml).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("- het -") else { return xml }
        let marker = "<w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:b/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr><w:t xml:space=\"preserve\">- HẾT -</w:t></w:r></w:p>"
        return xml + marker
    }

    /// Removes answer-key marks and highlight left in the template fields, and
    /// asks Word to refresh page-number fields when it opens the exported file.
    private static func cleanExamFormatting(in xml: String) -> String {
        var result = xml
        if let underlineRegex = try? NSRegularExpression(pattern: "<w:u\\b[^>]*/>|<w:u\\b[^>]*>.*?</w:u>", options: [.dotMatchesLineSeparators]) {
            result = underlineRegex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result), withTemplate: "")
        }
        if let yellowHighlightRegex = try? NSRegularExpression(pattern: "<w:highlight\\b(?=[^>]*w:val=\"yellow\")[^>]*/>|<w:highlight\\b(?=[^>]*w:val=\"yellow\")[^>]*>.*?</w:highlight>", options: [.dotMatchesLineSeparators]) {
            result = yellowHighlightRegex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result), withTemplate: "")
        }
        // Dirty fields make Word prompt before updating fields. Page-number
        // fields are recalculated by Word on their own, so keep the file quiet.
        result = result.replacingOccurrences(of: " w:dirty=\"true\"", with: "")
        result = simplifyingSectionPagesFields(in: result)
        if let deThiRegex = try? NSRegularExpression(pattern: #"\(Đề thi có\s*\d*\s*trang\)"#, options: [.caseInsensitive]) {
            result = deThiRegex.stringByReplacingMatches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result), withTemplate: "(Đề thi có 4 trang)")
        }
        return result
    }

    /// Converts complex section-page fields to simple fields while retaining the cached value.
    /// The body copy is replaced by a first-page header field later because Word may leave it stale.
    private static func simplifyingSectionPagesFields(in xml: String) -> String {
        let beginPattern = "<w:fldChar\\b(?=[^>]*w:fldCharType=\"begin\")[^>]*/>"
        let endPattern = "<w:fldChar\\b(?=[^>]*w:fldCharType=\"end\")[^>]*/>"
        guard let beginRegex = try? NSRegularExpression(pattern: beginPattern),
              let endRegex = try? NSRegularExpression(pattern: endPattern) else { return xml }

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
               let textRegex = try? NSRegularExpression(pattern: "<w:t(?:\\s+[^>]*)?>(.*?)</w:t>", options: [.dotMatchesLineSeparators]),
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
    private static func normalizeTypography(in xml: String) -> String {
        let fontAndSize = "<w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/>"
        var result = xml

        if let propertiesRegex = try? NSRegularExpression(pattern: "<w:rPr\\b[^>]*>.*?</w:rPr>", options: [.dotMatchesLineSeparators]) {
            let matches = propertiesRegex.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result)).reversed()
            for match in matches {
                guard let range = Range(match.range, in: result) else { continue }
                var properties = String(result[range])
                if let fontsRegex = try? NSRegularExpression(pattern: "<w:rFonts\\b[^>]*/>") {
                    properties = fontsRegex.stringByReplacingMatches(in: properties, range: NSRange(properties.startIndex..<properties.endIndex, in: properties), withTemplate: "")
                }
                if let sizeRegex = try? NSRegularExpression(pattern: "<w:sz(?:Cs)?\\b[^>]*/>") {
                    properties = sizeRegex.stringByReplacingMatches(in: properties, range: NSRange(properties.startIndex..<properties.endIndex, in: properties), withTemplate: "")
                }
                if let opening = properties.range(of: ">") {
                    let font = "<w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/>"
                    let size = "<w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/>"
                    properties.insert(contentsOf: font, at: opening.upperBound)
                    let latePropertyPattern = "<w:(?:highlight|u|effect|bdr|shd|fitText|vertAlign|rtl|cs|em|lang)\\b"
                    if let latePropertyRegex = try? NSRegularExpression(pattern: latePropertyPattern),
                       let lateProperty = latePropertyRegex.firstMatch(in: properties, range: NSRange(properties.startIndex..<properties.endIndex, in: properties)),
                       let sizeInsertion = Range(lateProperty.range, in: properties)?.lowerBound {
                        properties.insert(contentsOf: size, at: sizeInsertion)
                    } else if let close = properties.range(of: "</w:rPr>") {
                        properties.insert(contentsOf: size, at: close.lowerBound)
                    }
                    result.replaceSubrange(range, with: properties)
                }
            }
        }

        // Some Word runs inherit their font only from a style. Give those runs
        // explicit properties too so template styles cannot switch the typeface.
        if let bareRunRegex = try? NSRegularExpression(pattern: "<w:r\\b[^>]*>(?!<w:rPr\\b)") {
            let matches = bareRunRegex.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result)).reversed()
            for match in matches {
                guard let range = Range(match.range, in: result) else { continue }
                result.insert(contentsOf: "<w:rPr>\(fontAndSize)</w:rPr>", at: range.upperBound)
            }
        }
        return result
    }

    private static func ensureExamHeader(in xml: String, info: ExamExportInfo, code: Int, pageCount: Int = 4) -> String {
        let folded = xml.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        guard !(folded.contains("ho va ten") && folded.contains("ma de") && folded.contains("nam hoc")) else { return xml }
        return examHeaderXML(info: info, code: code, pageCount: pageCount) + xml
    }

    private static func examHeaderXML(info: ExamExportInfo, code: Int, pageCount: Int = 4) -> String {
        let school = info.school.isEmpty ? "TRƯỜNG THCS VÀ THPT PHÚ TÂN" : info.school
        let group = info.group.isEmpty ? "TỔ LÝ - TIN" : info.group
        let title = info.title.isEmpty ? "ĐỀ KIỂM TRA THƯỜNG XUYÊN LẦN 1" : info.title
        let academicYear = info.academicYear.isEmpty ? "2026 - 2027" : info.academicYear
        let subject = info.subject.isEmpty ? "VẬT LÍ" : info.subject
        let grade = info.grade.isEmpty || subject.range(of: "\\b\(NSRegularExpression.escapedPattern(for: info.grade))\\s*$", options: [.regularExpression, .caseInsensitive]) != nil ? "" : " \(info.grade)"
        let duration = info.durationMinutes.isEmpty ? "45" : info.durationMinutes
        let borders = "<w:top w:val=\"nil\"/><w:left w:val=\"nil\"/><w:bottom w:val=\"nil\"/><w:right w:val=\"nil\"/><w:insideH w:val=\"nil\"/><w:insideV w:val=\"nil\"/>"
        let pageCountRun = "<w:r><w:rPr><w:i/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>(Đề thi có 4 trang)</w:t></w:r>"
        let headerCellLeft = "<w:tc><w:tcPr><w:tcW w:w=\"5102\" w:type=\"dxa\"/></w:tcPr><w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>\(escape(school))</w:t><w:br/></w:r><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:b/><w:sz w:val=\"24\"/></w:rPr><w:t>\(escape(group))</w:t><w:br/><w:br/></w:r><w:r><w:t>--------------------</w:t><w:br/></w:r>\(pageCountRun)</w:p></w:tc>"
        let headerCellRight = "<w:tc><w:tcPr><w:tcW w:w=\"5102\" w:type=\"dxa\"/></w:tcPr><w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:b/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>\(escape(title))</w:t><w:br/></w:r><w:r><w:rPr><w:b/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>NĂM HỌC \(escape(academicYear))</w:t><w:br/></w:r><w:r><w:rPr><w:b/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>MÔN: \(escape(subject + grade))</w:t><w:br/></w:r><w:r><w:rPr><w:i/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>Thời gian làm bài: \(escape(duration)) phút</w:t></w:r></w:p></w:tc>"
        let headerTable = "<w:tbl><w:tblPr><w:tblStyle w:val=\"TDTN_Table\"/><w:tblW w:type=\"auto\" w:w=\"0\"/><w:tblBorders>\(borders)</w:tblBorders></w:tblPr><w:tblGrid><w:gridCol w:w=\"5102\"/><w:gridCol w:w=\"5102\"/></w:tblGrid><w:tr>\(headerCellLeft)\(headerCellRight)</w:tr></w:tbl><w:p/>"
        let studentTable = "<w:tbl><w:tblPr><w:tblStyle w:val=\"TDTN_Table\"/><w:tblW w:type=\"auto\" w:w=\"0\"/><w:tblBorders><w:top w:val=\"nil\"/><w:left w:val=\"nil\"/><w:bottom w:val=\"nil\"/><w:right w:val=\"nil\"/><w:insideH w:val=\"nil\"/><w:insideV w:val=\"nil\"/></w:tblBorders></w:tblPr><w:tblGrid><w:gridCol w:w=\"6123\"/><w:gridCol w:w=\"2041\"/><w:gridCol w:w=\"2041\"/></w:tblGrid><w:tr><w:tc><w:tcPr><w:tcW w:w=\"6123\" w:type=\"dxa\"/><w:tcBorders><w:bottom w:sz=\"8\" w:val=\"single\" w:color=\"000000\"/></w:tcBorders></w:tcPr><w:p><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>Họ và tên: ..............................................................</w:t></w:r></w:p></w:tc><w:tc><w:tcPr><w:tcW w:w=\"2041\" w:type=\"dxa\"/><w:tcBorders><w:bottom w:sz=\"8\" w:val=\"single\" w:color=\"000000\"/></w:tcBorders></w:tcPr><w:p><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>SBD: ................</w:t></w:r></w:p></w:tc><w:tc><w:tcPr><w:tcW w:w=\"2041\" w:type=\"dxa\"/><w:tcBorders><w:bottom w:sz=\"8\" w:val=\"single\" w:color=\"000000\"/></w:tcBorders></w:tcPr><w:p><w:pPr><w:jc w:val=\"center\"/></w:pPr><w:r><w:rPr><w:b/><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\"/><w:sz w:val=\"24\"/></w:rPr><w:t>Mã đề \(code)</w:t></w:r></w:p></w:tc></w:tr></w:tbl><w:p/>"
        return headerTable + studentTable
    }

    private static func generatedFooter(code: Int, rightTabPosition: Int, pageCount: Int = 4) -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:ftr xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:p><w:pPr><w:tabs><w:tab w:val=\"right\" w:pos=\"\(rightTabPosition)\"/></w:tabs><w:jc w:val=\"left\"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr><w:t>Mã đề \(code)</w:t><w:tab/></w:r><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr><w:t xml:space=\"preserve\">Trang </w:t></w:r><w:fldSimple w:instr=\"PAGE\"><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr><w:t>1</w:t></w:r></w:fldSimple><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr><w:t>/</w:t></w:r><w:fldSimple w:instr=\"SECTIONPAGES\"><w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr><w:t>\(pageCount)</w:t></w:r></w:fldSimple></w:p></w:ftr>"
    }

    static func parseTemplateBody(_ body: String) -> TemplateBody {
        var result = TemplateBody()
        var currentPart: TemplatePart?
        var currentQuestion: TemplateQuestion?
        var currentQuestionHasOptions = false

        func finishQuestion() {
            guard let question = currentQuestion else { return }
            currentPart?.questions.append(question)
            currentQuestion = nil
            currentQuestionHasOptions = false
        }
        func finishPart() {
            finishQuestion()
            if let part = currentPart { result.parts.append(part) }
            currentPart = nil
        }

        for block in topLevelXMLBlocks(in: body) {
            let text = visibleText(in: block).trimmingCharacters(in: .whitespacesAndNewlines)
            if let partName = detectedPart(in: text) {
                finishPart()
                currentPart = TemplatePart(name: partName, leadingBlocks: [block])
                continue
            }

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

            if isPartInstruction(text) {
                if currentPart != nil {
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
            } else if hasNumPr {
                if currentPart == nil { currentPart = TemplatePart(name: "Phần I") }
                finishQuestion()
                let nextNum = (currentPart?.questions.count ?? 0) + 1
                currentQuestion = TemplateQuestion(sourceNumber: nextNum, blocks: [block])
                currentQuestionHasOptions = false
                continue
            }

            let isEssayPart = currentPart?.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains("tu luan") == true || currentPart?.name == "Phần IV" || (currentPart?.leadingBlocks.contains(where: { WordImportService.isEssayInstruction(visibleText(in: $0)) }) == true)
            let isOpt = isOptionOrAssertionText(text) && !isEssayPart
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

    private static func isOptionOrAssertionText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: #"^[A-D]\s*[:.]"#, options: .regularExpression) != nil ||
           trimmed.range(of: #"^[a-d]\s*[:\)]"#, options: .regularExpression) != nil {
            return true
        }
        let inlinePattern = #"(?:^|[\s\t]+|(?<=[;)\],]))([B-D]\s*[:.]|[b-d]\s*[:\)])"#
        guard let regex = try? NSRegularExpression(pattern: inlinePattern) else { return false }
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

    static func isPartInstruction(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.range(of: #"^(?:Câu|Question|Bài)\s*\d+\s*[:：.]"#, options: .regularExpression) != nil {
            return false
        }
        if trimmed.range(of: #"^[A-Da-d]\s*[\):.]"#, options: .regularExpression) != nil {
            return false
        }
        let folded = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "đ", with: "d")
        let patterns = [
            "thi sinh tra loi",
            "hoc sinh tra loi",
            "tra loi tu cau",
            "tu cau 1 den",
            "tu cau 1 den cau",
            "thi sinh trinh bay",
            "hoc sinh trinh bay",
            "trinh bay loi giai",
            "trinh bay chi tiet",
            "trinh bay chi tiet loi giai",
            "trinh bay",
            "loi giai",
            "ghi cong thuc",
            "cong thuc va don vi",
            "don vi thich hop",
            "trong moi y a",
            "trong moi y a), b)",
            "trong moi y a, b",
            "trong moi y",
            "chon dung hoac sai",
            "chon dung/sai",
            "dung hoac sai",
            "moi cau hoi thi sinh chi chon",
            "thi sinh chi chon mot phuong an",
            "chi chon mot phuong an",
            "chon mot phuong an",
            "thi sinh dien dap an",
            "thi sinh ghi dap an",
            "thi sinh dien",
            "thi sinh ghi",
            "thi sinh chon",
            "hoc sinh chon",
            "dien dap an",
            "ghi dap an",
            "dien ket qua",
            "ghi ket qua",
            "huong dan lam bai",
            "huong dan thi sinh",
            "phieu tra loi",
            "phieu tra loi trac nghiem",
            "cac cau hoi sau",
            "cac cau hoi sau day",
            "loi giai cac cau hoi",
            "luu y",
            "chu y"
        ]
        return patterns.contains { folded.contains($0) }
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
        let tokenPattern = "</?([A-Za-z_][A-Za-z0-9_.:-]*)(?:\\s[^<>]*?)?/?>"
        guard let regex = try? NSRegularExpression(pattern: tokenPattern, options: [.dotMatchesLineSeparators]) else { return [xml] }
        let nsRange = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        var stack: [String] = []
        var blockStart: String.Index?
        var blocks: [String] = []
        for match in regex.matches(in: xml, range: nsRange) {
            guard let range = Range(match.range, in: xml), let nameRange = Range(match.range(at: 1), in: xml) else { continue }
            let token = String(xml[range])
            let name = String(xml[nameRange])
            let isClosing = token.hasPrefix("</")
            let isSelfClosing = token.hasSuffix("/>")
            if isClosing {
                if !stack.isEmpty { _ = stack.popLast() }
                if stack.isEmpty, let start = blockStart {
                    let blk = String(xml[start..<range.upperBound])
                    blocks.append(contentsOf: splitBlockIfInstructionAndQuestion(blk))
                    blockStart = nil
                }
            } else if isSelfClosing {
                if stack.isEmpty {
                    if let blockStart {
                        let blk = String(xml[blockStart..<range.lowerBound])
                        blocks.append(contentsOf: splitBlockIfInstructionAndQuestion(blk))
                    }
                    blocks.append(token)
                    blockStart = nil
                }
            } else {
                if stack.isEmpty { blockStart = range.lowerBound }
                stack.append(name)
            }
        }
        if let blockStart {
            let blk = String(xml[blockStart...])
            blocks.append(contentsOf: splitBlockIfInstructionAndQuestion(blk))
        }
        return blocks
    }

    private static func splitBlockIfInstructionAndQuestion(_ block: String) -> [String] {
        guard block.hasPrefix("<w:p") else { return [block] }
        let text = visibleText(in: block).trimmingCharacters(in: .whitespacesAndNewlines)
        let qPattern = #"(?:^|[\n\r]|(?<=[.?!:;])\s*)(?:Câu|Question|Bài)\s*(\d+)(?:\s*\([^)]*\))?\s*[:：.]"#
        guard let qRegex = try? NSRegularExpression(pattern: qPattern, options: []),
              let match = qRegex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
              match.range.location > 0,
              isPartInstruction(text) else {
            return [block]
        }
        let runPattern = #"<w:r\b[^>]*>.*?</w:r>"#
        guard let runRegex = try? NSRegularExpression(pattern: runPattern, options: [.dotMatchesLineSeparators]) else { return [block] }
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
        guard splitIndex > 0 else { return [block] }

        let pPrPattern = #"<w:pPr\b.*?</w:pPr>"#
        var pPr = "<w:pPr/>"
        if let pPrRegex = try? NSRegularExpression(pattern: pPrPattern, options: [.dotMatchesLineSeparators]),
           let pPrMatch = pPrRegex.firstMatch(in: block, range: NSRange(location: 0, length: nsBlock.length)) {
            pPr = nsBlock.substring(with: pPrMatch.range)
        }

        let p1Runs = (0..<splitIndex).map { nsBlock.substring(with: runMatches[$0].range) }.joined()
        let p2Runs = (splitIndex..<runMatches.count).map { nsBlock.substring(with: runMatches[$0].range) }.joined()
        let p1 = "<w:p>\(pPr)\(p1Runs)</w:p>"
        let p2 = "<w:p>\(pPr)\(p2Runs)</w:p>"
        return [p1, p2]
    }

    private static func visibleText(in xml: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<[^>]+>", options: [.dotMatchesLineSeparators]) else { return xml }
        let range = NSRange(xml.startIndex..<xml.endIndex, in: xml)
        let noTags = regex.stringByReplacingMatches(in: xml, range: range, withTemplate: " ")
        return unescapeXML(noTags).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private static func detectedPart(in text: String) -> String? {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(
            pattern: #"(?:^|[\s\n\t]+)phan\s*([1-4]|iv|iii|ii|i)\b"#,
            options: [.caseInsensitive]
        ) else { return nil }
        let range = NSRange(folded.startIndex..<folded.endIndex, in: folded)
        guard let match = regex.firstMatch(in: folded, range: range), let valueRange = Range(match.range(at: 1), in: folded) else { return nil }
        let numeral = String(folded[valueRange]).uppercased()
        let normalized: String
        switch numeral {
        case "1", "I": normalized = "I"
        case "2", "II": normalized = "II"
        case "3", "III": normalized = "III"
        case "4", "IV": normalized = "IV"
        default: normalized = numeral
        }
        return "Phần \(normalized)"
    }

    private static func detectedQuestionNumber(in text: String) -> Int? {
        let pattern = #"^(?:Câu|Question|Bài)\s*(\d+)(?:\s*\([^)]*\))?\s*[:：.]"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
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

    private static func cleanOptionRuns(_ runs: String) -> String {
        var r = runs
        // 1. Strip leading tab runs: a run that contains ONLY <w:tab/> and optional <w:rPr>
        if let reg = try? NSRegularExpression(pattern: #"^(?:<w:r\b[^>]*>(?:<w:rPr\b[^>]*>(?:(?!</w:rPr>).)*</w:rPr>)?\s*<w:tab/>\s*</w:r>\s*)+"#, options: [.dotMatchesLineSeparators]) {
            r = reg.stringByReplacingMatches(in: r, range: NSRange(r.startIndex..<r.endIndex, in: r), withTemplate: "")
        }
        // 2. Strip leading <w:tab/> inside the first run before <w:t>
        if let reg = try? NSRegularExpression(pattern: #"^(<w:r\b[^>]*>(?:<w:rPr\b[^>]*>(?:(?!</w:rPr>).)*</w:rPr>)?)\s*<w:tab/>"#, options: [.dotMatchesLineSeparators]) {
            r = reg.stringByReplacingMatches(in: r, range: NSRange(r.startIndex..<r.endIndex, in: r), withTemplate: "$1")
        }
        // 3. Strip trailing tab runs
        if let reg = try? NSRegularExpression(pattern: #"(?:<w:r\b[^>]*>(?:<w:rPr\b[^>]*>(?:(?!</w:rPr>).)*</w:rPr>)?\s*<w:tab/>\s*</w:r>\s*)+$"#, options: [.dotMatchesLineSeparators]) {
            r = reg.stringByReplacingMatches(in: r, range: NSRange(r.startIndex..<r.endIndex, in: r), withTemplate: "")
        }
        // 4. Strip trailing <w:tab/> inside the last run
        if let reg = try? NSRegularExpression(pattern: #"<w:tab/>\s*(</w:r>)$"#, options: [.dotMatchesLineSeparators]) {
            r = reg.stringByReplacingMatches(in: r, range: NSRange(r.startIndex..<r.endIndex, in: r), withTemplate: "$1")
        }
        // 5. Collapse excessive trailing spaces before </w:t>
        if let reg = try? NSRegularExpression(pattern: #"(\s{2,})(</w:t>)"#, options: [.dotMatchesLineSeparators]) {
            r = reg.stringByReplacingMatches(in: r, range: NSRange(r.startIndex..<r.endIndex, in: r), withTemplate: " $2")
        }
        return r
    }

    private static func splitRunAtLabels(_ runXML: String, trueFalse: Bool) -> [String] {
        let textPattern = #"<w:t(?:\s+[^>]*)?>(.*?)</w:t>"#
        guard let textRegex = try? NSRegularExpression(pattern: textPattern, options: [.dotMatchesLineSeparators]),
              let match = textRegex.firstMatch(in: runXML, range: NSRange(runXML.startIndex..<runXML.endIndex, in: runXML)),
              let valueRange = Range(match.range(at: 1), in: runXML) else {
            return [runXML]
        }
        let text = String(runXML[valueRange])
        let labelPattern = trueFalse ? #"(?:^|[\s\t\n]+|(?<=[;)\],]))([b-d]\s*[:\)])"# : #"(?:^|[\s\t\n]+|(?<=[;)\],]))([B-D]\s*[:.])"#
        guard let labelRegex = try? NSRegularExpression(pattern: labelPattern) else { return [runXML] }
        let matches = labelRegex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text))
        guard !matches.isEmpty else { return [runXML] }

        let rPr: String
        if let rPrRegex = try? NSRegularExpression(pattern: #"<w:rPr\b[^>]*>.*?</w:rPr>"#, options: [.dotMatchesLineSeparators]),
           let rPrMatch = rPrRegex.firstMatch(in: runXML, range: NSRange(runXML.startIndex..<runXML.endIndex, in: runXML)),
           let rPrRange = Range(rPrMatch.range, in: runXML) {
            rPr = String(runXML[rPrRange])
        } else {
            rPr = ""
        }

        var result: [String] = []
        var lastIndex = text.startIndex
        for m in matches {
            guard let captureRange = Range(m.range(at: 1), in: text) else { continue }
            let splitIndex = captureRange.lowerBound
            if WordImportService.isPrecededByDegreeOrUnit(in: text, before: splitIndex) {
                continue
            }
            if splitIndex > lastIndex {
                let chunk = String(text[lastIndex..<splitIndex])
                result.append("<w:r>\(rPr)<w:t xml:space=\"preserve\">\(chunk)</w:t></w:r>")
            }
            lastIndex = splitIndex
        }
        if lastIndex < text.endIndex {
            let chunk = String(text[lastIndex...])
            result.append("<w:r>\(rPr)<w:t xml:space=\"preserve\">\(chunk)</w:t></w:r>")
        }
        return result.isEmpty ? [runXML] : result
    }

    private static func splitCombinedParagraphRuns(_ block: String, trueFalse: Bool) -> String {
        guard let paragraphEnd = block.range(of: "</w:p>", options: .backwards)?.lowerBound else { return block }
        let pPrRegex = try? NSRegularExpression(pattern: #"<w:pPr\b[^>]*>.*?</w:pPr>"#, options: [.dotMatchesLineSeparators])
        let pPrEnd: String.Index
        if let match = pPrRegex?.firstMatch(in: block, range: NSRange(block.startIndex..<block.endIndex, in: block)),
           let range = Range(match.range, in: block) {
            pPrEnd = range.upperBound
        } else {
            pPrEnd = block.startIndex
        }

        let prefix = String(block[..<pPrEnd])
        let body = String(block[pPrEnd..<paragraphEnd])
        let suffix = String(block[paragraphEnd...])

        let runPattern = #"<w:r\b[^>]*>(?:(?!</w:r>).)*?</w:r>"#
        guard let runRegex = try? NSRegularExpression(pattern: runPattern, options: [.dotMatchesLineSeparators]) else { return block }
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

    private static func extractOptionData(from optionBlocks: [String], trueFalse: Bool) -> (segments: [OptionSegment], configs: [OptionBlockConfig]) {
        let runPattern = #"<w:r\b[^>]*>(?:(?!</w:r>).)*?</w:r>"#
        let textPattern = #"<w:t(?:\s+[^>]*)?>(.*?)</w:t>"#
        guard let runRegex = try? NSRegularExpression(pattern: runPattern, options: [.dotMatchesLineSeparators]),
              let textRegex = try? NSRegularExpression(pattern: textPattern, options: [.dotMatchesLineSeparators]),
              let pPrRegex = try? NSRegularExpression(pattern: #"<w:pPr\b[^>]*>.*?</w:pPr>"#, options: [.dotMatchesLineSeparators]) else {
            return ([], [])
        }

        var allSegments: [OptionSegment] = []
        var configs: [OptionBlockConfig] = []

        for originalBlock in optionBlocks {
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
                let pat = trueFalse ? #"^\s*([a-d])\s*[:\)]"# : #"^\s*([A-D])\s*[:.]"#
                if let regex = try? NSRegularExpression(pattern: pat),
                   let m = regex.firstMatch(in: t, range: NSRange(t.startIndex..<t.endIndex, in: t)),
                   let capRange = Range(m.range(at: 1), in: t) {
                    optStarts.append(item.range.lowerBound)
                    let lbl = String(t[capRange])
                    optLabels.append(trueFalse ? lbl.lowercased() : lbl.uppercased())
                } else {
                    let singlePat = trueFalse ? #"^\s*([a-d])\s*$"# : #"^\s*([A-D])\s*$"#
                    if let sRegex = try? NSRegularExpression(pattern: singlePat),
                       let sm = sRegex.firstMatch(in: t, range: NSRange(t.startIndex..<t.endIndex, in: t)),
                       let scapRange = Range(sm.range(at: 1), in: t),
                       i + 1 < runsWithText.count {
                        let nextT = runsWithText[i + 1].text
                        let punctPat = trueFalse ? #"^\s*[:\)]"# : #"^\s*[:.]"#
                        if nextT.range(of: punctPat, options: .regularExpression) != nil {
                            optStarts.append(item.range.lowerBound)
                            let lbl = String(t[scapRange])
                            optLabels.append(trueFalse ? lbl.lowercased() : lbl.uppercased())
                        }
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
        let pattern = #"^(?:[A-D]\s*[:.]|(?:Đáp\s*án|ĐÁP\s*ÁN|DAP\s*AN|Đ/?A|DA|Key|KEY|KQ|Kết\s*quả|KẾT\s*QUẢ|Trả\s*lời|TRẢ\s*LỜI)\s*[:：.-]?)"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            if regex.firstMatch(in: trimmed, range: range) != nil {
                return true
            }
        }
        let numPattern = #"^-?\d+(?:[,.]\d+)?(?:\s*[a-zA-Z%°/]+)?$"#
        if let regex = try? NSRegularExpression(pattern: numPattern, options: []) {
            let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            if regex.firstMatch(in: trimmed, range: range) != nil {
                return true
            }
        }
        return false
    }

    private static func renderQuestion(_ question: TemplateQuestion, mixed: MixedQuestion) -> [String] {
        let blocks = question.blocks
        guard !blocks.isEmpty else { return [] }

        // For Essay (Tự luận): keep all question blocks intact, only update question number on the first block
        if mixed.type == .essay {
            var essayBlocks = blocks
            if !essayBlocks.isEmpty {
                essayBlocks[0] = replacingQuestionNumber(in: essayBlocks[0], with: mixed.number)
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
                        resultBlocks.append(replacingQuestionNumber(in: splitFirst[0], with: mixed.number))
                        for extra in splitFirst.dropFirst() {
                            resultBlocks.append(cleanStemParagraph(extra))
                        }
                    } else {
                        resultBlocks.append(replacingQuestionNumber(in: block, with: mixed.number))
                    }
                } else {
                    if isAnswerKeyText(t) {
                        continue
                    }
                    resultBlocks.append(cleanStemParagraph(block))
                }
            }
            return resultBlocks
        }

        let isTrueFalse = mixed.type == .trueFalse
        let desiredOptions = isTrueFalse ? mixed.assertions : mixed.options
        let labels = (0..<max(desiredOptions.count, 26)).map { label(at: $0, trueFalse: isTrueFalse) }
        let sourceIndices = isTrueFalse ? mixed.sourceAssertionIndices : mixed.sourceOptionIndices

        let firstOptionIndex = blocks.indices.dropFirst().firstIndex(where: { isOptionOrAssertionText(visibleText(in: blocks[$0])) }) ?? blocks.count
        var stemBlocks = Array(blocks[..<firstOptionIndex])
        let optionBlocks = Array(blocks[firstOptionIndex...])

        let splitFirst = splitStemIfContainsImage(stemBlocks[0])
        if splitFirst.count > 1 {
            stemBlocks[0] = replacingQuestionNumber(in: splitFirst[0], with: mixed.number)
            for (idx, extra) in splitFirst.dropFirst().enumerated() {
                stemBlocks.insert(cleanStemParagraph(extra), at: 1 + idx)
            }
        } else {
            stemBlocks[0] = replacingQuestionNumber(in: stemBlocks[0], with: mixed.number)
        }
        for i in 1..<stemBlocks.count {
            stemBlocks[i] = cleanStemParagraph(stemBlocks[i])
        }

        guard !desiredOptions.isEmpty, !optionBlocks.isEmpty else { return stemBlocks + optionBlocks }

        let (segments, configs) = extractOptionData(from: optionBlocks, trueFalse: isTrueFalse)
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
                let relabelled = replacingChoiceLabel(in: seg.runs, label: lbl, trueFalse: isTrueFalse)
                relabelledOptions.append(relabelled)
            }

            func effectiveLength(_ runs: String) -> Double {
                let textLen = Double(visibleText(in: runs).trimmingCharacters(in: .whitespacesAndNewlines).count)
                var mathLen = 0.0
                let widthPattern = #"width:([0-9\.]+)pt"#
                if let regex = try? NSRegularExpression(pattern: widthPattern) {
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

            let tabRun = "<w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr><w:tab/></w:r>"

            let pPr1Line = "<w:pPr><w:tabs><w:tab w:val=\"left\" w:pos=\"360\"/><w:tab w:val=\"left\" w:pos=\"2600\"/><w:tab w:val=\"left\" w:pos=\"4840\"/><w:tab w:val=\"left\" w:pos=\"7080\"/></w:tabs><w:spacing w:before=\"40\" w:after=\"40\" w:line=\"240\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr></w:pPr>"

            let pPr2Lines = "<w:pPr><w:tabs><w:tab w:val=\"left\" w:pos=\"360\"/><w:tab w:val=\"left\" w:pos=\"4840\"/></w:tabs><w:spacing w:before=\"40\" w:after=\"40\" w:line=\"240\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr></w:pPr>"

            let pPr4Lines = "<w:pPr><w:tabs><w:tab w:val=\"left\" w:pos=\"360\"/></w:tabs><w:spacing w:before=\"40\" w:after=\"40\" w:line=\"240\" w:lineRule=\"auto\"/><w:ind w:left=\"0\" w:right=\"0\" w:firstLine=\"0\"/><w:jc w:val=\"left\"/><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr></w:pPr>"

            let wasSingleLineOriginally = (configs.count == 1 && configs[0].optionCount == 4)
            let wasTwoLinesOriginally = (configs.count == 2 && configs.allSatisfy { $0.optionCount == 2 })

            var reorderedParagraphs: [String] = []
            if relabelledOptions.count == 4 {
                if (wasSingleLineOriginally && maxOptionLen <= 22) || (maxOptionLen <= 18 && totalOptionLen <= 70) {
                    let p = "<w:p>\(pPr1Line)\(tabRun)\(relabelledOptions[0])\(tabRun)\(relabelledOptions[1])\(tabRun)\(relabelledOptions[2])\(tabRun)\(relabelledOptions[3])</w:p>"
                    reorderedParagraphs = [p]
                } else if (wasTwoLinesOriginally && maxOptionLen <= 44) || (maxOptionLen <= 38 && totalOptionLen <= 145) {
                    let p1 = "<w:p>\(pPr2Lines)\(tabRun)\(relabelledOptions[0])\(tabRun)\(relabelledOptions[1])</w:p>"
                    let p2 = "<w:p>\(pPr2Lines)\(tabRun)\(relabelledOptions[2])\(tabRun)\(relabelledOptions[3])</w:p>"
                    reorderedParagraphs = [p1, p2]
                } else {
                    reorderedParagraphs = relabelledOptions.map { "<w:p>\(pPr4Lines)\(tabRun)\($0)</w:p>" }
                }
            } else if relabelledOptions.count == 2 {
                if (wasSingleLineOriginally && maxOptionLen <= 44) || maxOptionLen <= 38 {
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
           let split = splitCombinedChoiceParagraph(blocks[choiceBlocks[0].0], sourceIndices: sourceIndices, labels: labels, trueFalse: isTrueFalse) {
            var output = blocks
            output.replaceSubrange(choiceBlocks[0].0...choiceBlocks[0].0, with: split)
            if !output.isEmpty {
                output[0] = replacingQuestionNumber(in: output[0], with: mixed.number)
            }
            return output
        }
        guard choiceBlocks.count >= desiredOptions.count, let insertionIndex = choiceBlocks.first?.0 else {
            return stemBlocks + optionBlocks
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
                    return stemBlocks + optionBlocks
                }
                found = available.remove(at: foundIndex)
            }
            let lbl = label(at: index, trueFalse: isTrueFalse)
            reordered.append(replacingChoiceLabel(in: blocks[found.0], label: lbl, trueFalse: isTrueFalse))
        }
        let choiceIndices = Set(choiceBlocks.map(\.0))
        var output: [String] = []
        for (index, block) in blocks.enumerated() {
            if index == insertionIndex { output.append(contentsOf: reordered) }
            if !choiceIndices.contains(index) { output.append(block) }
        }
        if !output.isEmpty {
            output[0] = replacingQuestionNumber(in: output[0], with: mixed.number)
        }
        return output
    }

    private static func splitCombinedChoiceParagraph(_ xml: String, sourceIndices: [Int], labels: [String], trueFalse: Bool) -> [String]? {
        let runPattern = #"<w:r\b[^>]*>(?:(?!</w:r>).)*?</w:r>"#
        let textPattern = #"<w:t(?:\s[^>]*)?>(.*?)</w:t>"#
        guard let runRegex = try? NSRegularExpression(pattern: runPattern, options: [.dotMatchesLineSeparators]),
              let textRegex = try? NSRegularExpression(pattern: textPattern, options: [.dotMatchesLineSeparators]),
              let labelRegex = try? NSRegularExpression(pattern: trueFalse ? #"^\s*([a-d])\)"# : #"^\s*([A-D])\."#, options: [.caseInsensitive]),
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

        let tabRunRegex = try? NSRegularExpression(pattern: #"<w:r\b[^>]*>(?:(?!</w:r>).)*?<w:tab\b[^>]*/>(?:(?!</w:r>).)*</w:r>"#, options: [.dotMatchesLineSeparators])
        func withoutTabs(_ value: String) -> String {
            guard let tabRunRegex else { return value }
            return tabRunRegex.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..<value.endIndex, in: value), withTemplate: "")
        }
        let prefix = withoutTabs(String(xml[..<first]))
        var segments: [String] = []
        for index in sourceIndices {
            let start = optionStarts[index]
            let nextStart = optionStarts.first(where: { $0 > start }) ?? paragraphEnd
            let sourceSegment = withoutTabs(String(xml[start..<nextStart]))
            let lbl = label(at: segments.count, trueFalse: trueFalse)
            segments.append(prefix + replacingChoiceLabel(in: sourceSegment, label: lbl, trueFalse: trueFalse) + "</w:p>")
        }
        return segments
    }

    private static func choiceText(in xml: String, trueFalse: Bool) -> (label: String, content: String)? {
        let text = visibleText(in: xml).trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = trueFalse ? "^([a-d])\\)\\s*(.*)$" : "^([A-D])\\.\\s*(.*)$"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range), let labelRange = Range(match.range(at: 1), in: text), let contentRange = Range(match.range(at: 2), in: text) else { return nil }
        return (String(text[labelRange]), String(text[contentRange]))
    }

    private static func normalizedContent(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isImageParagraph(_ xml: String) -> Bool {
        let containsImg = xml.contains("<w:drawing") ||
                          xml.contains("<pic:pic") ||
                          xml.contains("<a:blip") ||
                          (xml.contains("<v:imagedata") && !xml.contains("ProgID=\"Equation") && !xml.contains("o:ole=") && !xml.contains("Equation.DSMT4")) ||
                          (xml.contains("<w:pict") && !xml.contains("ProgID=\"Equation") && !xml.contains("o:ole=") && !xml.contains("Equation.DSMT4"))
        guard containsImg else { return false }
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
        let containsImg = xml.contains("<w:drawing") ||
                          xml.contains("<pic:pic") ||
                          xml.contains("<a:blip") ||
                          (xml.contains("<v:imagedata") && !xml.contains("ProgID=\"Equation") && !xml.contains("o:ole=") && !xml.contains("Equation.DSMT4")) ||
                          (xml.contains("<w:pict") && !xml.contains("ProgID=\"Equation") && !xml.contains("o:ole=") && !xml.contains("Equation.DSMT4"))
        guard containsImg else { return [xml] }
        let textLen = visibleText(in: xml).trimmingCharacters(in: .whitespacesAndNewlines).count
        guard textLen > 25 else { return [xml] }

        let imagePattern = #"(<w:r\b[^>]*>(?:(?!</w:r>).)*?(?:<w:drawing\b|<w:pict\b|<pic:pic\b).*?</w:r>)"#
        guard let regex = try? NSRegularExpression(pattern: imagePattern, options: [.dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)),
              let imgRange = Range(match.range, in: xml) else {
            return [xml]
        }

        let textPart = String(xml[..<imgRange.lowerBound]) + "</w:p>"
        let imgPart = "<w:p>" + String(xml[imgRange.lowerBound...])
        return [textPart, imgPart]
    }

    private static func cleanStemParagraph(_ xml: String) -> String {
        guard !xml.hasPrefix("<w:tbl") else { return xml }
        var cleanXml = xml
        if let numPrRegex = try? NSRegularExpression(pattern: #"<w:numPr\b[^>]*>.*?</w:numPr>"#, options: [.dotMatchesLineSeparators]) {
            cleanXml = numPrRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml), withTemplate: "")
        }
        if let pStyleRegex = try? NSRegularExpression(pattern: #"<w:pStyle\b[^>]*/>"#, options: [.dotMatchesLineSeparators]) {
            cleanXml = pStyleRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml), withTemplate: "")
        }
        if let indRegex = try? NSRegularExpression(pattern: #"<w:ind\b[^>]*/>"#, options: [.dotMatchesLineSeparators]) {
            cleanXml = indRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml), withTemplate: "")
        }
        if let spacingRegex = try? NSRegularExpression(pattern: #"<w:spacing\b[^>]*/>"#, options: [.dotMatchesLineSeparators]) {
            cleanXml = spacingRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml), withTemplate: "")
        }
        if let jcRegex = try? NSRegularExpression(pattern: #"<w:jc\b[^>]*/>"#, options: [.dotMatchesLineSeparators]) {
            cleanXml = jcRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml), withTemplate: "")
        }

        let hasImage = isImageParagraph(cleanXml)
        let isCaption = isCaptionParagraph(visibleText(in: cleanXml))
        let jcVal = (hasImage || isCaption) ? "center" : "both"

        if hasImage {
            if let tabRunRegex = try? NSRegularExpression(pattern: #"<w:r\b[^>]*>(?:(?!</w:r>).)*?<w:tab\b[^>]*/>(?:(?!</w:r>).)*?</w:r>"#, options: [.dotMatchesLineSeparators]) {
                cleanXml = tabRunRegex.stringByReplacingMatches(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml), withTemplate: "")
            }
            cleanXml = cleanXml.replacingOccurrences(of: "<wp:align>left</wp:align>", with: "<wp:align>center</wp:align>")
        }

        let standardElements = #"<w:spacing w:before="60" w:after="40" w:line="240" w:lineRule="auto"/><w:ind w:left="0" w:right="0" w:firstLine="0"/><w:jc w:val="\#(jcVal)"/>"#

        if let pPrRegex = try? NSRegularExpression(pattern: #"<w:pPr\b[^>]*>(.*?)</w:pPr>"#, options: [.dotMatchesLineSeparators]),
           let match = pPrRegex.firstMatch(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml)),
           let range = Range(match.range, in: cleanXml) {
            if let closeTag = cleanXml.range(of: "</w:pPr>", range: range) {
                cleanXml.insert(contentsOf: standardElements, at: closeTag.lowerBound)
            }
        } else if let selfCloseRegex = try? NSRegularExpression(pattern: #"<w:pPr\b[^>]*/>"#),
                  let match = selfCloseRegex.firstMatch(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml)),
                  let range = Range(match.range, in: cleanXml) {
            cleanXml.replaceSubrange(range, with: "<w:pPr>\(standardElements)</w:pPr>")
        } else if let pRegex = try? NSRegularExpression(pattern: #"<w:p\b[^>]*>"#),
                  let match = pRegex.firstMatch(in: cleanXml, range: NSRange(cleanXml.startIndex..<cleanXml.endIndex, in: cleanXml)),
                  let range = Range(match.range, in: cleanXml) {
            cleanXml.insert(contentsOf: "<w:pPr>\(standardElements)</w:pPr>", at: range.upperBound)
        }

        return cleanXml
    }

    private static func stripLeadingTabsInStem(_ xml: String) -> String {
        guard let pPrRegex = try? NSRegularExpression(pattern: #"<w:pPr\b[^>]*>.*?</w:pPr>"#, options: [.dotMatchesLineSeparators]) else { return xml }
        let pPrEnd: String.Index
        if let match = pPrRegex.firstMatch(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)),
           let range = Range(match.range, in: xml) {
            pPrEnd = range.upperBound
        } else if let openRegex = try? NSRegularExpression(pattern: #"<w:p\b[^>]*>"#),
                  let match = openRegex.firstMatch(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml)),
                  let range = Range(match.range, in: xml) {
            pPrEnd = range.upperBound
        } else {
            pPrEnd = xml.startIndex
        }

        let prefix = String(xml[..<pPrEnd])
        var body = String(xml[pPrEnd...])

        if let reg = try? NSRegularExpression(pattern: #"^(?:\s*<w:r\b[^>]*>(?:<w:rPr\b[^>]*>(?:(?!</w:rPr>).)*</w:rPr>)?\s*<w:tab/>\s*</w:r>\s*)+"#, options: [.dotMatchesLineSeparators]) {
            body = reg.stringByReplacingMatches(in: body, range: NSRange(body.startIndex..<body.endIndex, in: body), withTemplate: "")
        }
        if let reg = try? NSRegularExpression(pattern: #"^(<w:r\b[^>]*>(?:<w:rPr\b[^>]*>(?:(?!</w:rPr>).)*</w:rPr>)?)\s*<w:tab/>"#, options: [.dotMatchesLineSeparators]) {
            body = reg.stringByReplacingMatches(in: body, range: NSRange(body.startIndex..<body.endIndex, in: body), withTemplate: "$1")
        }
        return prefix + body
    }

    private static func stripQuestionLabel(from xml: String) -> (xml: String, pointsText: String, detectedSep: String) {
        let pattern = #"<w:t(?:\s+[^>]*)?>(.*?)</w:t>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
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
            let start = fullText.count
            fullText += rawVal
            nodeSpans.append((valRange, start, fullText.count, rawVal))
        }

        let labelPattern = #"^\s*(?:Câu|Question|Bài)\s*\d*(?:\s*([:：.]))?\s*(?:\s*(\([^)]*(?:điểm|đ|diem)[^)]*\)))?\s*([:：.]?)\s*"#
        guard let labelRegex = try? NSRegularExpression(pattern: labelPattern, options: [.caseInsensitive]),
              let mLabel = labelRegex.firstMatch(in: fullText, range: NSRange(location: 0, length: (fullText as NSString).length)) else {
            return (xml, "", ".")
        }

        var sep1 = ""
        if mLabel.range(at: 1).location != NSNotFound {
            sep1 = (fullText as NSString).substring(with: mLabel.range(at: 1))
        }
        var pointsText = ""
        if mLabel.range(at: 2).location != NSNotFound {
            let pts = (fullText as NSString).substring(with: mLabel.range(at: 2)).trimmingCharacters(in: .whitespaces)
            if !pts.isEmpty { pointsText = " " + pts }
        }
        var sep2 = ""
        if mLabel.range(at: 3).location != NSNotFound {
            sep2 = (fullText as NSString).substring(with: mLabel.range(at: 3))
        }
        let allSep = sep1 + sep2
        let detectedSep = (allSep.contains(":") || allSep.contains("：")) ? ":" : "."

        let charsToRemove = mLabel.range.length
        var newXml = xml
        for span in nodeSpans.reversed() {
            guard let swiftRange = Range(span.range, in: newXml) else { continue }
            if span.end <= charsToRemove {
                newXml.replaceSubrange(swiftRange, with: "")
            } else if span.start < charsToRemove && charsToRemove < span.end {
                let sliceIdx = charsToRemove - span.start
                let remVal = String(span.val.dropFirst(sliceIdx))
                newXml.replaceSubrange(swiftRange, with: escape(remVal))
            }
        }

        if let emptyRunRegex = try? NSRegularExpression(pattern: #"<w:r\b[^>]*>\s*<w:t(?:\s+[^>]*)?>\s*</w:t>\s*</w:r>"#) {
            newXml = emptyRunRegex.stringByReplacingMatches(in: newXml, range: NSRange(location: 0, length: (newXml as NSString).length), withTemplate: "")
        }

        return (newXml, pointsText, detectedSep)
    }

    private static func replacingQuestionNumber(in xml: String, with number: Int) -> String {
        var cleanXml = stripLeadingTabsInStem(xml)
        cleanXml = cleanStemParagraph(cleanXml)

        let (strippedXml, pointsText, detectedSep) = stripQuestionLabel(from: cleanXml)
        let boldLabel = "<w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:b/><w:bCs/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr><w:t xml:space=\"preserve\">Câu \(number)\(pointsText)\(detectedSep) </w:t></w:r>"

        var result = strippedXml
        if let pPrEnd = result.range(of: "</w:pPr>") {
            result.insert(contentsOf: boldLabel, at: pPrEnd.upperBound)
        } else if let pStart = result.range(of: ">") {
            result.insert(contentsOf: boldLabel, at: pStart.upperBound)
        }
        return result
    }

    private static func stripChoiceLabel(from xml: String, trueFalse: Bool) -> String {
        let pattern = #"<w:t(?:\s+[^>]*)?>(.*?)</w:t>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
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
            let start = fullText.count
            fullText += rawVal
            nodeSpans.append((valRange, start, fullText.count, rawVal))
        }

        let punctuation = trueFalse ? #"[:\)]"# : #"[:.]"#
        let labelPattern = #"^\s*[A-Da-d]\s*"# + punctuation + #"\s*"#
        guard let labelRegex = try? NSRegularExpression(pattern: labelPattern),
              let mLabel = labelRegex.firstMatch(in: fullText, range: NSRange(location: 0, length: (fullText as NSString).length)) else {
            return xml
        }

        let charsToRemove = mLabel.range.length
        var newXml = xml
        for span in nodeSpans.reversed() {
            guard let swiftRange = Range(span.range, in: newXml) else { continue }
            if span.end <= charsToRemove {
                newXml.replaceSubrange(swiftRange, with: "")
            } else if span.start < charsToRemove && charsToRemove < span.end {
                let sliceIdx = charsToRemove - span.start
                let remVal = String(span.val.dropFirst(sliceIdx))
                newXml.replaceSubrange(swiftRange, with: escape(remVal))
            }
        }

        if let emptyRunRegex = try? NSRegularExpression(pattern: #"<w:r\b[^>]*>\s*<w:t(?:\s+[^>]*)?>\s*</w:t>\s*</w:r>"#) {
            newXml = emptyRunRegex.stringByReplacingMatches(in: newXml, range: NSRange(location: 0, length: (newXml as NSString).length), withTemplate: "")
        }

        return newXml
    }

    private static func replacingChoiceLabel(in xml: String, label: String, trueFalse: Bool) -> String {
        let suffix = trueFalse ? ")" : "."
        let boldLabel = "<w:r><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:cs=\"Times New Roman\"/><w:b/><w:bCs/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/></w:rPr><w:t xml:space=\"preserve\">\(label)\(suffix) </w:t></w:r>"
        let stripped = stripChoiceLabel(from: xml, trueFalse: trueFalse)
        if stripped.contains("<w:p") {
            if let pPrEnd = stripped.range(of: "</w:pPr>") {
                var res = stripped
                res.insert(contentsOf: boldLabel, at: pPrEnd.upperBound)
                return res
            } else if let pPrSelf = stripped.range(of: "<w:pPr/>") {
                var res = stripped
                res.insert(contentsOf: boldLabel, at: pPrSelf.upperBound)
                return res
            } else if let pOpen = stripped.range(of: "<w:p"),
                      let pOpenEnd = stripped.range(of: ">", range: pOpen.lowerBound..<stripped.endIndex) {
                var res = stripped
                res.insert(contentsOf: boldLabel, at: pOpenEnd.upperBound)
                return res
            }
        }
        return boldLabel + stripped
    }

    private static func sanitizeDocumentBody(_ xml: String) -> String {
        let rDirectlyBeforeP = #"(<w:r\b(?:(?!</w:r>).)*?</w:r>)\s*(<w:p\b(?:(?!</w:p>).)*?</w:p>)"#
        guard let regex = try? NSRegularExpression(pattern: rDirectlyBeforeP, options: [.dotMatchesLineSeparators]) else { return xml }
        var result = xml
        var passCount = 0
        while passCount < 50 {
            passCount += 1
            let nsRange = NSRange(result.startIndex..<result.endIndex, in: result)
            guard let match = regex.firstMatch(in: result, range: nsRange) else { break }
            guard let fullRange = Range(match.range, in: result),
                  let rRange = Range(match.range(at: 1), in: result),
                  let pRange = Range(match.range(at: 2), in: result) else { break }
            let rTag = String(result[rRange])
            var pTag = String(result[pRange])
            if let pPrEnd = pTag.range(of: "</w:pPr>") {
                pTag.insert(contentsOf: rTag, at: pPrEnd.upperBound)
            } else if let pPrSelf = pTag.range(of: "<w:pPr/>") {
                pTag.insert(contentsOf: rTag, at: pPrSelf.upperBound)
            } else if let pOpen = pTag.range(of: "<w:p"),
                      let pOpenEnd = pTag.range(of: ">", range: pOpen.lowerBound..<pTag.endIndex) {
                pTag.insert(contentsOf: rTag, at: pOpenEnd.upperBound)
            }
            result.replaceSubrange(fullRange, with: pTag)
        }
        return result
    }

    private static func replaceFirstTextNode(in xml: String, transform: (String) -> String?) -> String {
        let pattern = #"<w:t\b([^>]*)>(.*?)</w:t>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return xml }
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
        guard let regex = try? NSRegularExpression(pattern: #"(?:^|[\s\n\t]+)phan\s*([1-4]|iv|iii|ii|i)\b"#, options: [.caseInsensitive]),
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
        guard let regex = try? NSRegularExpression(pattern: "(?i)(Thời\\s*gian\\s*làm\\s*bài\\s*:\\s*)\\d+") else { return text }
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
        let chunkSize = 24
        let chunks = stride(from: 0, to: variants.count, by: chunkSize).map {
            Array(variants[$0..<min($0 + chunkSize, variants.count)])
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

    private static func buildTNMakerJSON(variants: [MixedVariant]) -> String {
        var parts: [String] = [
            "\"success\":true",
            "\"type\":5"
        ]
        for variant in variants {
            let codeKey = variant.code < 1000 ? String(format: "%03d", variant.code) : String(variant.code)
            let answerString = makeTNMakerAnswerString(variant: variant)
            let escaped = answerString.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            parts.append("\"\(codeKey)\":\"\(escaped)\"")
        }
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
            let labels = ["a", "b", "c", "d"]
            let count = q.assertions.isEmpty ? 4 : q.assertions.count
            return labels.prefix(count).map { trueLabels.contains($0) ? "Đ" : "S" }.joined()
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
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaledImage, from: scaledImage.extent) else { return nil }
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
        try zip.run()
        zip.waitUntilExit()
        try? FileManager.default.removeItem(at: directory)
        guard zip.terminationStatus == 0 else {
            throw NSError(domain: "MMix", code: 8, userInfo: [NSLocalizedDescriptionKey: "Không thể tạo file Excel đáp án."])
        }
    }

    private static func answerWorksheetXML(variants: [MixedVariant], rows: [MixedQuestion]) -> String {
        var xmlRows: [String] = []
        let header = ["Câu\\Mã Đề"] + variants.map { String($0.code) }
        xmlRows.append(answerRowXML(1, values: header, header: true))
        for (index, row) in rows.enumerated() {
            let answers = variants.map { variant in
                variant.questions.first(where: { samePart($0.part, row.part) && $0.number == row.number }).map(answerValue) ?? ""
            }
            xmlRows.append(answerRowXML(index + 2, values: [String(row.number)] + answers))
        }
        let finalColumn = excelColumnName(variants.count + 1)
        let lastRow = max(rows.count + 1, 1)
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><dimension ref=\"A1:\(finalColumn)\(lastRow)\"/><sheetViews><sheetView showGridLines=\"1\" workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight=\"18\"/><cols><col min=\"1\" max=\"1\" width=\"14\" customWidth=\"1\"/><col min=\"2\" max=\"\(variants.count + 1)\" width=\"12\" customWidth=\"1\"/></cols><sheetData>\(xmlRows.joined())</sheetData><autoFilter ref=\"A1:\(finalColumn)\(lastRow)\"/><pageMargins left=\"0.7\" right=\"0.7\" top=\"0.75\" bottom=\"0.75\" header=\"0.3\" footer=\"0.3\"/></worksheet>"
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
            let labels = ["a", "b", "c", "d"]
            return labels.prefix(question.assertions.count).map { trueLabels.contains($0) ? "Đ" : "S" }.joined()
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

    private static func documentXML(variants: [MixedVariant], info: ExamExportInfo) -> String {
        var paragraphs: [String] = []
        for (variantIndex, variant) in variants.enumerated() {
            if variantIndex > 0 { paragraphs.append("<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>") }
            if !info.school.isEmpty { paragraphs.append(paragraph(info.school, bold: true)) }
            if !info.group.isEmpty { paragraphs.append(paragraph(info.group)) }
            paragraphs.append(paragraph(info.title, bold: true))
            paragraphs.append(paragraph("Năm học: \(info.academicYear)"))
            let classText = info.grade.isEmpty ? "" : "    Lớp: \(info.grade)"
            paragraphs.append(paragraph("Môn: \(info.subject)\(classText)    Thời gian làm bài: \(info.durationMinutes) phút"))
            paragraphs.append(paragraph("Họ và tên: ........................................................    SBD: ...................."))
            paragraphs.append(paragraph("MÃ ĐỀ \(variant.code)", bold: true))
            var currentPart = ""
            for question in variant.questions {
                if question.part != currentPart { currentPart = question.part; paragraphs.append(paragraph(currentPart, bold: true)) }
                paragraphs.append(paragraph("Câu \(question.number). \(question.stem)"))
                if question.type == .multipleChoice { paragraphs += question.options.map { paragraph($0) } }
                if question.type == .trueFalse { paragraphs += question.assertions.map { paragraph($0) } }
                if question.type == .shortAnswer { paragraphs.append(paragraph("")) }
            }
            paragraphs.append(paragraph("- HẾT -", bold: true))
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>\(paragraphs.joined())<w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/><w:pgMar w:top=\"1134\" w:right=\"1134\" w:bottom=\"1134\" w:left=\"1134\"/></w:sectPr></w:body></w:document>"
    }

    private static func paragraph(_ text: String, bold: Bool = false) -> String {
        let props = bold ? "<w:rPr><w:b/></w:rPr>" : ""
        return "<w:p><w:r>\(props)<w:t xml:space=\"preserve\">\(escape(text))</w:t></w:r></w:p>"
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let contentTypes = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/></Types>"
    private static let rootRelationships = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>"
    private static let documentRelationships = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"></Relationships>"

    private static func showError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.runModal()
    }
}
