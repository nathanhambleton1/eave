import AppKit
import SwiftUI

/// Owns the panel: where it sits, when it opens and closes, and how it moves.
///
/// While closed nothing here runs. The window is only as big as the notch and the system says when the
/// mouse arrives, so there is no watching the mouse in the background.
@MainActor
final class NotchController: NSObject, NSWindowDelegate {
    static let shared = NotchController()

    private let model = NotchModel.shared
    let panel = NotchPanel()
    private let container = NotchContainer(frame: .zero)
    private(set) lazy var motion = Motion(view: container)
    private var screen: NSScreen?
    private var hoverWork: DispatchWorkItem?
    private var watch: Timer?
    private var outsideSince: Date?
    private var keyMonitor: Any?
    private var incomingDrag = false
    private var closing = false

    func start() {
        let host = NSHostingView(rootView: RootView().environment(model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        // The content keeps one size and stays pinned to the top middle while the window changes around it.
        // If it resized too, SwiftUI would animate that as well and the drop would slide in from the side.
        let canvas = CGSize(width: NotchModel.openWidth + 120, height: 700)
        host.frame = NSRect(x: (container.bounds.width - canvas.width) / 2, y: container.bounds.height - canvas.height, width: canvas.width, height: canvas.height)
        host.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        container.addSubview(host)
        panel.contentView = container
        panel.delegate = self

        container.onEnter = { [weak self] in self?.mouseEntered() }
        container.onExit = { [weak self] in self?.mouseLeft() }
        container.onDragEnter = { [weak self] in self?.dragEntered() }
        container.onDragExit = { [weak self] in self?.dragExited() }
        container.onDrop = { ShelfStore.shared.add(from: $0) }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NotchController.shared.goHome() }
        }
        motion.onRest = { [weak self] in self?.settle() }
        goHome()
        panel.orderFrontRegardless()
        trackMusicWings()
    }

    // MARK: Opening and closing

    func open(_ tab: Tab, byKeyboard: Bool = false) {
        hoverWork?.cancel()
        hoverWork = nil
        if byKeyboard, !model.isOpen, let mouse = screenWithMouse(), mouse != screen { use(mouse) }
        model.byKeyboard = byKeyboard
        let fresh = !model.isOpen
        if fresh {
            model.session += 1
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        let target = model.openSize(for: tab)
        makeRoom(for: target)
        withAnimation(.smooth(duration: 0.28 * motion.slowness)) {
            model.tab = tab
            model.isOpen = true
        }
        if fresh { model.glassy = true; motion.pour(to: target) } else { motion.morph(to: target) }

        SystemStats.shared.run(tab == .home || tab == .system)
        if fresh || tab == .home { Music.shared.refresh() }
        if tab == .settings { Prefs.shared.refreshLogin() }
        if byKeyboard { panel.makeKeyAndOrderFront(nil) }
        startWatching()
    }

    func close() {
        guard model.isOpen, !closing else { return }
        closing = true
        defer { closing = false }
        stopWatching()
        SystemStats.shared.run(false)
        // Give the keyboard back to whatever had it.
        if panel.isKeyWindow { panel.orderOut(nil); panel.orderFrontRegardless() }
        model.dropTargeted = false
        model.byKeyboard = false
        makeRoom(for: model.closedSize)
        withAnimation(.easeOut(duration: 0.12 * motion.slowness)) { model.isOpen = false }
        motion.retract(to: model.closedSize)
    }

    func toggleSearch() {
        if model.isOpen, model.tab == .search { close() } else { open(.search, byKeyboard: true) }
    }

    func searchHeightChanged(_ height: CGFloat) {
        guard abs(model.searchHeight - height) > 0.5 else { return }
        // The list asks for this in the middle of its own layout, which is no time to resize the window.
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.model.searchHeight = height
                guard self.model.isOpen, self.model.tab == .search else { return }
                self.makeRoom(for: self.model.openSize)
                self.motion.morph(to: self.model.openSize)
            }
        }
    }

    // MARK: Mouse and drags

    private func mouseEntered() {
        guard !model.isOpen, Prefs.shared.openOnHover, NSEvent.pressedMouseButtons == 0 else { return }
        if model.hasNotch {
            makeRoom(for: model.closedSize)
            motion.swell(model.closedSize, true)
        }
        hoverWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.model.isOpen else { return }
            self.hoverWork = nil
            if self.rect(for: self.model.closedSize).insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) {
                self.open(.home)
            } else {
                self.mouseLeft()
            }
        }
        hoverWork = work
        // Long enough that a mouse passing through to the menu bar doesn't set it off.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: work)
    }

    private func mouseLeft() {
        guard !model.isOpen else { return }
        hoverWork?.cancel()
        hoverWork = nil
        if model.hasNotch { motion.swell(model.closedSize, false) }
    }

    private func dragEntered() {
        incomingDrag = true
        open(.shelf)
        withAnimation(.smooth(duration: 0.2)) { model.dropTargeted = true }
    }

    private func dragExited() {
        incomingDrag = false
        withAnimation(.smooth(duration: 0.2)) { model.dropTargeted = false }
    }

    private func startWatching() {
        outsideSince = nil
        guard watch == nil else { return }
        // Only while open. In the default run loop mode, so an open menu pauses it.
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated { NotchController.shared.checkMouse() }
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .default)
        watch = timer
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { Keys.handle(event) } ? nil : event
        }
    }

    private func stopWatching() {
        watch?.invalidate()
        watch = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func checkMouse() {
        let inside = rect(for: model.openSize).insetBy(dx: -10, dy: -10).contains(NSEvent.mouseLocation)
        // A button held since before the mouse left means scrubbing, or dragging something out.
        let busy = incomingDrag || (NSEvent.pressedMouseButtons != 0 && outsideSince == nil)
        if inside || busy || model.byKeyboard {
            outsideSince = nil
        } else if let since = outsideSince {
            if Date().timeIntervalSince(since) > 0.25 { close() }
        } else {
            outsideSince = Date()
        }
    }

    /// Clicking into a text field gives the panel the keyboard. From then on it stays until it's dismissed, so the
    /// mouse drifting off in the middle of a word doesn't close it.
    func windowDidBecomeKey(_ notification: Notification) {
        if model.isOpen { model.byKeyboard = true }
    }

    func windowDidResignKey(_ notification: Notification) {
        if model.isOpen, model.byKeyboard { close() }
    }

    // MARK: Geometry

    private func rect(for size: CGSize) -> NSRect {
        let frame = (screen ?? NSScreen.main)?.frame ?? .zero
        return NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height)
    }

    /// The window grows before the shape does and shrinks once it has come to rest, so the shape always has
    /// room to overshoot and the window never covers more of the screen than it has to.
    private func makeRoom(for size: CGSize) {
        setWindow(CGSize(width: max(size.width, model.width), height: max(size.height, model.height)), margin: 64)
    }

    private func settle() {
        if model.isOpen {
            setWindow(model.openSize, margin: 30)
        } else if !hoverPending {
            model.glassy = false
            goHome()
        }
    }

    /// Swollen, and waiting to see whether the mouse stays.
    private var hoverPending: Bool { hoverWork.map { !$0.isCancelled } ?? false }

    private func setWindow(_ size: CGSize, margin: CGFloat) {
        let base = rect(for: size)
        // Whole points on both sides of the middle, so nothing shifts sideways as the window changes.
        let half = (base.width / 2 + margin).rounded(.up)
        let target = NSRect(x: base.midX - half, y: base.minY - margin, width: half * 2, height: base.height + margin).integral
        if panel.frame != target { panel.setFrame(target, display: true) }
    }

    private func screenWithMouse() -> NSScreen? { NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } }

    /// Closed, it waits on the screen with the notch, wherever it was last used.
    private func goHome() {
        guard !model.isOpen, let home = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else { return }
        use(home)
        motion.rest(at: model.closedSize)
        setWindow(model.closedSize, margin: 0)
    }

    private func use(_ new: NSScreen) {
        screen = new
        if let left = new.auxiliaryTopLeftArea, let right = new.auxiliaryTopRightArea, new.safeAreaInsets.top > 0 {
            model.hasNotch = true
            model.notch = CGSize(width: right.minX - left.maxX, height: new.safeAreaInsets.top)
        } else {
            model.hasNotch = false
            model.notch = CGSize(width: 0, height: 34)
        }
    }

    /// The closed notch widens for the music's cover and bars, and narrows again when it stops.
    private func trackMusicWings() {
        withObservationTracking { _ = model.showsMusic } onChange: {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let me = NotchController.shared
                    if !me.model.isOpen {
                        me.makeRoom(for: me.model.closedSize)
                        me.motion.widen(to: me.model.closedSize.width)
                    }
                    me.trackMusicWings()
                }
            }
        }
    }
}
