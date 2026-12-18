import AppKit

func reviewView(_ text: String, options: NSStackView?) -> NSStackView {
    let content = NSStackView(views: [reportView(text)])
    content.orientation = .vertical
    content.alignment = .leading
    content.spacing = 10
    if let options { content.addArrangedSubview(options) }
    content.frame.size = content.fittingSize
    return content
}

func reportText(notes: LaunchNotes?, changes: [String] = [], warnings: [String] = []) -> String {
    var sections = [String]()
    func section(_ title: String, _ items: [String]) {
        guard !items.isEmpty else { return }
        let lines = items.prefix(100).map { "•  " + $0 }
        let rest = items.count > 100 ? "\n… and \(items.count - 100) more entries." : ""
        sections.append(title + "\n" + lines.joined(separator:"\n") + rest)
    }
    section("Needs attention", warnings + (notes?.warnings ?? []))
    section("Repair log", changes)
    if let notes {
        section("Launch checks", notes.checks)
        if let history = notes.history { sections.append(history) }
    }
    return sections.joined(separator: "\n\n")
}

// Bounded even for deeply nested apps. Keep the action buttons visible and allow copying.
func reportView(_ string: String) -> NSScrollView {
    let width: CGFloat = 390
    let font = NSFont.systemFont(ofSize: 13)
    let text = NSMutableAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
    for line in ["Needs attention", "Repair log", "Launch checks"] {
        let range = (string as NSString).range(of: line + "\n")
        if range.location != NSNotFound {
            text.addAttribute(.font, value: NSFont.systemFont(ofSize:13, weight:.semibold), range: range)
        }
    }
    let height = ceil(text.boundingRect(with: .init(width:width - 23, height:.greatestFiniteMagnitude),
                                       options:[.usesLineFragmentOrigin,.usesFontLeading]).height) + 8
    let limit = min(285, (NSScreen.main?.visibleFrame.height ?? 800) * 0.36)
    let scroll = NSScrollView(frame:.init(x:0, y:0, width:width, height:min(limit,height)))
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
    scroll.heightAnchor.constraint(equalToConstant: min(limit,height)).isActive = true
    let view = NSTextView(frame: .init(x:0, y:0, width:scroll.contentSize.width, height:height))
    view.isEditable = false
    view.isSelectable = true
    view.isVerticallyResizable = true
    view.isHorizontallyResizable = false
    view.autoresizingMask = [.width]
    view.textContainer?.widthTracksTextView = true
    view.textContainer?.lineFragmentPadding = 0
    view.drawsBackground = false
    view.textStorage?.setAttributedString(text)
    scroll.documentView = view
    view.scrollToBeginningOfDocument(nil)
    return scroll
}
