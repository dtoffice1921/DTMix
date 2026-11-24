import SwiftUI
import QuickLookUI
import AppKit

struct WordDocumentQuickLookView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WordDocumentQLContainerView {
        let container = WordDocumentQLContainerView(frame: NSRect(x: 0, y: 0, width: 800, height: 430))
        container.load(url: url)
        return container
    }

    func updateNSView(_ container: WordDocumentQLContainerView, context: Context) {
        container.load(url: url)
    }
}

final class WordDocumentQLContainerView: NSView {
    private var previewView: QLPreviewView?
    private var currentURL: URL?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupPreview()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        setupPreview()
    }

    private func setupPreview() {
        let pv = QLPreviewView(frame: bounds, style: .normal) ?? QLPreviewView()
        pv.autoresizingMask = [.width, .height]
        addSubview(pv)
        self.previewView = pv
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            DispatchQueue.main.async { [weak self] in
                self?.previewView?.refreshPreviewItem()
            }
        }
    }

    func load(url: URL) {
        guard currentURL?.standardizedFileURL != url.standardizedFileURL || previewView?.previewItem == nil else { return }
        currentURL = url
        previewView?.previewItem = url as NSURL
        DispatchQueue.main.async { [weak self] in
            self?.previewView?.refreshPreviewItem()
        }
    }
}
