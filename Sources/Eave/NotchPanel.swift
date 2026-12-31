import AppKit

/// Floats over the menu bar on every space, and takes the keyboard without taking the app in front away.
final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The system would otherwise push the window down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Notices the mouse near the closed notch. It can't be seen and clicks go straight through it, but macOS still says
/// when the mouse moves over it. So nothing has to watch the mouse while it's anywhere else.
final class NearbyPanel: NSPanel {
    var onMove: () -> Void = {} { didSet { (contentView as? Feeler)?.onMove = onMove } }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        contentView = Feeler(frame: .zero)
        setAccessibilityElement(false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    private final class Feeler: NSView {
        var onMove: () -> Void = {}

        override init(frame: NSRect) {
            super.init(frame: frame)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag, .activeAlways, .inVisibleRect], owner: self))
        }

        required init?(coder: NSCoder) { fatalError() }
        override func mouseEntered(with event: NSEvent) { onMove() }
        override func mouseMoved(with event: NSEvent) { onMove() }
        override func mouseExited(with event: NSEvent) { onMove() }
    }
}

/// Holds the SwiftUI content, and takes anything dropped on it.
final class NotchContainer: NSView {
    var onDragEnter: () -> Void = {}
    var onDragExit: () -> Void = {}
    var onDrop: (NSPasteboard) -> Bool = { _ in false }

    /// Keeps one size and hangs from the exact top middle, whatever size the window is. Autoresizing can't be
    /// trusted with this: it shares out rounding and starting offsets, and the panel drifted sideways.
    var content: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let content { addSubview(content); hang() }
        }
    }

    private var pinned: (view: NSView, place: CGRect)?

    /// Puts something on top of the content, at a place measured from the top middle, and keeps it there.
    func pin(_ view: NSView, at place: CGRect) {
        if view.superview !== self { addSubview(view) }
        pinned = (view, place)
        hang()
    }

    private func hang() {
        if let pinned, pinned.view.superview === self {
            let p = pinned.place
            pinned.view.frame = NSRect(x: bounds.midX + p.minX, y: bounds.maxY - p.maxY, width: p.width, height: p.height)
        }
        guard let content else { return }
        content.setFrameOrigin(NSPoint(x: bounds.midX - content.frame.width / 2, y: bounds.maxY - content.frame.height))
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        hang()
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizesSubviews = false
        let promises = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        registerForDraggedTypes([.fileURL, .URL, .string, .png, .tiff] + promises)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Things dragged out of Eave shouldn't land back on it.
    private func isOwn(_ info: NSDraggingInfo) -> Bool { info.draggingSource != nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isOwn(sender) else { return [] }
        onDragEnter()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { isOwn(sender) ? [] : .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { onDragExit() }
    override func draggingEnded(_ sender: NSDraggingInfo) { onDragExit() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { !isOwn(sender) && onDrop(sender.draggingPasteboard) }
}
