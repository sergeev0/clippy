import AppKit

private func retroFont(_ size: CGFloat) -> NSFont {
    NSFont(name: "Tahoma", size: size) ?? NSFont(name: "Verdana", size: size) ?? .systemFont(ofSize: size)
}

final class FloatingWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(_ view: NSView) {
        super.init(contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        contentView = view
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        appearance = NSAppearance(named: .aqua)
    }
}

final class Paperclip: NSImageView {
    var onClick: (() -> Void)?
    var onMove: ((NSPoint) -> Void)?
    var onOptions: (() -> Void)?
    private var start = NSPoint.zero
    private var origin = NSPoint.zero
    private var dragged = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        start = NSEvent.mouseLocation
        origin = window?.frame.origin ?? .zero
        dragged = false
    }
    override func mouseDragged(with event: NSEvent) {
        let here = NSEvent.mouseLocation
        let dx = here.x - start.x, dy = here.y - start.y
        if !dragged && hypot(dx, dy) < 3 { return }
        dragged = true
        onMove?(NSPoint(x: origin.x + dx, y: origin.y + dy))
    }
    override func mouseUp(with event: NSEvent) {
        if dragged {
            if let frame = window?.frame { UserDefaults.standard.set(NSStringFromPoint(frame.origin), forKey: "position") }
        } else { onClick?() }
    }
    override func rightMouseDown(with event: NSEvent) { onOptions?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

final class ClassicButton: NSButton {
    init(_ label: String, _ rect: NSRect, _ hint: String) {
        super.init(frame: rect)
        title = label
        toolTip = hint
        isBordered = false
        setButtonType(.momentaryPushIn)
        font = retroFont(12)
        focusRingType = .exterior
    }

    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        // Windows 95 raised edge, reversed while pressed.
        let down = isHighlighted
        let shades: [CGFloat] = down ? [1, 0.3, 0.5, 0.82] : [0.08, 1, 0.5, 0.87]
        var rect = bounds
        for (i, shade) in shades.enumerated() {
            NSColor(white: shade, alpha: 1).setFill()
            rect.fill()
            if i % 2 == 0 { rect = NSRect(x: rect.minX, y: rect.minY, width: rect.width - 1, height: rect.height - 1) }
            else { rect = NSRect(x: rect.minX + 1, y: rect.minY + 1, width: rect.width - 1, height: rect.height - 1) }
        }
        NSColor(white: 0.8, alpha: 1).setFill()
        rect.fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font!, .foregroundColor: isEnabled ? NSColor.black : NSColor.darkGray
        ]
        let size = (title as NSString).size(withAttributes: attributes)
        let offset: CGFloat = down ? 1 : 0
        (title as NSString).draw(at: NSPoint(x: round((bounds.width - size.width) / 2) + offset,
                                            y: round((bounds.height - size.height) / 2) + offset),
                                withAttributes: attributes)
    }
}

final class Balloon: NSView {
    static let width: CGFloat = 324
    private let scroll = NSScrollView()
    private let answer = NSTextView()
    let input = NSTextField()
    let talk = ClassicButton("Talk", .init(x: 16, y: 33, width: 78, height: 24), "Start dictation")
    let mode = ClassicButton("Balloon ▾", .init(x: 100, y: 33, width: 112, height: 24), "Choose how Clippy replies")
    let options = ClassicButton("Options…", .init(x: 218, y: 33, width: 90, height: 24), "Language, speech and chat options")
    let send = ClassicButton("Send", .init(x: 249, y: 65, width: 59, height: 25), "Send your question")
    let dismiss = ClassicButton("×", .zero, "Hide balloon and cancel any activity")
    private var tailX: CGFloat = 240
    private var tailAbove = false
    private var bodyHeight: CGFloat = 155

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        answer.drawsBackground = false
        answer.isEditable = false
        answer.isSelectable = true
        answer.font = retroFont(14)
        answer.textColor = .black
        answer.textContainer?.lineFragmentPadding = 0
        answer.textContainerInset = .zero
        answer.textContainer?.widthTracksTextView = true
        answer.isVerticallyResizable = true
        answer.isHorizontallyResizable = false
        answer.autoresizingMask = .width
        answer.setAccessibilityLabel("Clippy’s reply")
        scroll.documentView = answer
        input.frame = NSRect(x: 16, y: 65, width: 227, height: 25)
        input.font = retroFont(13)
        input.textColor = .black
        input.backgroundColor = .white
        input.isBezeled = true
        input.bezelStyle = .squareBezel
        input.placeholderString = "Type a question…"
        input.setAccessibilityLabel("Your question")
        input.usesSingleLineMode = true
        input.cell?.isScrollable = true
        input.focusRingType = .none
        dismiss.setAccessibilityLabel("Hide balloon")
        for view in [scroll, input, talk, mode, options, send, dismiss] as [NSView] { addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError() }

    // AppKit coordinates originate at the bottom left. Flip the tail near the top of a display.
    func position(near avatar: NSRect, inside visible: NSRect) {
        let width = min(Self.width, visible.width)
        let above = visible.maxY - avatar.maxY
        let below = avatar.minY - visible.minY
        tailAbove = above < bodyHeight + 20 && below > above
        let height = min(bodyHeight + 20, max(144, tailAbove ? below : above))
        let x = min(max(visible.minX, avatar.midX - width + 70), visible.maxX - width)
        let y = tailAbove ? avatar.minY - height : avatar.maxY
        tailX = min(width - 28, max(28, avatar.midX - x - 5))
        window?.setFrame(NSRect(x: round(x), y: round(y), width: width, height: height), display: false)
        let base: CGFloat = tailAbove ? 0 : 20
        for button in [talk, mode, options] { button.frame.origin.y = base + 13 }
        send.frame.origin.y = base + 45
        input.frame.origin.y = base + 45
        dismiss.frame = NSRect(x: width - 29, y: height - (tailAbove ? 20 : 0) - 27, width: 17, height: 17)
        scroll.frame = NSRect(x: 17, y: base + 82, width: width - 54, height: height - 116)
        answer.setFrameSize(NSSize(width: scroll.contentSize.width, height: scroll.contentSize.height))
        if let container = answer.textContainer, let layout = answer.layoutManager {
            layout.ensureLayout(for: container)
            answer.setFrameSize(NSSize(width: scroll.contentSize.width,
                                       height: max(scroll.contentSize.height, ceil(layout.usedRect(for: container).height) + 4)))
        }
        needsDisplay = true
        window?.invalidateShadow()
    }

    func display(_ message: String) {
        answer.string = message
        let size = NSSize(width: Self.width - 57, height: CGFloat.greatestFiniteMagnitude)
        let textHeight = (message as NSString).boundingRect(with: size, options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                              attributes: [.font: answer.font!]).height
        bodyHeight = 100 + min(230, max(38, ceil(textHeight) + 4))
        answer.scrollToBeginningOfDocument(nil)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath()
        let left: CGFloat = 1, right = bounds.width - 1, radius: CGFloat = 12
        let bottom: CGFloat = 21, top = bounds.height - 1
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { .init(x: x, y: tailAbove ? bounds.height - y : y) }
        path.move(to: point(left + radius, bottom))
        let base = tailX + (tailX > bounds.midX ? -16 : 16)
        path.line(to: point(base - 13, bottom))
        path.line(to: point(tailX, 2))
        path.line(to: point(base + 13, bottom))
        path.line(to: point(right - radius, bottom))
        path.curve(to: point(right, bottom + radius), controlPoint1: point(right - 4, bottom), controlPoint2: point(right, bottom + 4))
        path.line(to: point(right, top - radius))
        path.curve(to: point(right - radius, top), controlPoint1: point(right, top - 4), controlPoint2: point(right - 4, top))
        path.line(to: point(left + radius, top))
        path.curve(to: point(left, top - radius), controlPoint1: point(left + 4, top), controlPoint2: point(left, top - 4))
        path.line(to: point(left, bottom + radius))
        path.curve(to: point(left + radius, bottom), controlPoint1: point(left, bottom + 4), controlPoint2: point(left + 4, bottom))
        path.close()
        NSColor(srgbRed: 1, green: 1, blue: 0.8, alpha: 1).setFill()
        path.fill()
        NSColor.black.setStroke()
        path.lineWidth = 1.5
        path.lineJoinStyle = .round
        path.stroke()
    }
}
