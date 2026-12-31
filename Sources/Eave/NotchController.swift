import AppKit
import SwiftUI

/// Owns the panel: where it sits, when it opens and closes, and how it moves.
///
/// While closed nothing here runs. The window is only as big as the notch and the system says when the
/// mouse comes near, so there is no watching the mouse in the background.
@MainActor
final class NotchController: NSObject, NSWindowDelegate {
    static let shared = NotchController()

    private let model = NotchModel.shared
    let panel = NotchPanel()
    private let container = NotchContainer(frame: .zero)
    private(set) lazy var motion = Motion(view: container)
    private let nearby = NearbyPanel()
    private var screen: NSScreen?
    /// Where the mouse was when it was last heard from, while closed.
    private var mouse = Mouse.away
    private enum Mouse { case away, near, touching }
    private var hoverWork: DispatchWorkItem?
    private var watch: Timer?
    private var outsideSince: Date?
    private var keyMonitor: Any?
    private var incomingDrag = false
    private var closing = false
    /// Stays open while a color is picked from somewhere else on the screen.
    private var pickingColor = false

    func start() {
        let host = NSHostingView(rootView: RootView().environment(model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        // The content keeps one size and stays pinned to the top middle while the window changes around it.
        // If it resized too, SwiftUI would animate that as well and the drop would slide in from the side.
        host.setFrameSize(NSSize(width: NotchModel.openWidth + 120, height: 700))
        container.content = host
        panel.contentView = container
        panel.delegate = self

        // Pictures and measurements shouldn't depend on where someone's mouse happens to be.
        if !Snapshots.requested { nearby.onMove = { [weak self] in self?.mouseMoved(to: NSEvent.mouseLocation) } }
        container.onDragEnter = { [weak self] in self?.dragEntered() }
        container.onDragExit = { [weak self] in self?.dragExited() }
        container.onDrop = { ShelfStore.shared.add(from: $0) }

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NotchController.shared.goHome() }
        }
        motion.slowness = Prefs.shared.settings.pace.slowness
        motion.onRest = { [weak self] in self?.settle() }
        goHome()
        panel.orderFrontRegardless()
        listenNearby()
        trackMusicWings()
    }

    // MARK: Opening and closing

    func open(_ tab: Tab, byKeyboard: Bool = false) {
        hoverWork?.cancel()
        hoverWork = nil
        nearby.orderOut(nil)
        if byKeyboard, !model.isOpen, let mouse = screenWithMouse(), mouse != screen { use(mouse) }
        model.byKeyboard = byKeyboard
        let fresh = !model.isOpen
        if fresh {
            model.session += 1
            // Straight to what's wanted, not from home to there while the panel opens.
            instantly { model.tab = tab }
            if !Snapshots.requested, Prefs.shared.settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }
        let target = model.openSize(for: tab)
        makeRoom(for: sharesRoom(tab) ? sharedRoom : target)
        // Not `withAnimation`: that reaches everything that changes, and has every word that's different redrawn for every
        // frame. What should move says so for itself, in RootView.
        model.tab = tab
        model.isOpen = true
        model.surfaced = true
        if fresh { model.glassy = true; motion.pour(to: target) } else { motion.morph(to: target) }

        // Reads a settings file, so not in the middle of the animation.
        if fresh { DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { MainActor.assumeIsolated { HotKey.shared.choose() } } }
        SystemStats.shared.run(tab == .home || tab == .system)
        if fresh || tab == .home { Music.shared.refresh() }
        if tab == .settings { Prefs.shared.refreshLogin() }
        if byKeyboard, !Snapshots.requested { panel.makeKeyAndOrderFront(nil) }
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
        if Tab.main.contains(model.tab) { model.lastTab = model.tab }
        makeRoom(for: model.closedSize)
        model.isOpen = false
        motion.retract(to: model.closedSize)
        listenNearby()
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

    /// Something about the mouse changed while it was near the closed notch. Leans towards it, and opens once it touches.
    func mouseMoved(to point: NSPoint) {
        guard !model.isOpen else { return }
        let notch = rect(for: model.closedSize)
        let was = mouse
        // The top edge of the screen counts as the notch, not as just outside it.
        if notch.insetBy(dx: 0, dy: -1).contains(point) {
            mouse = .touching
        } else {
            mouse = model.hasNotch && Prefs.shared.settings.leans && nearbyRect.contains(point) ? .near : .away
        }
        if mouse == .near {
            makeRoom(for: model.closedSize)
            motion.lean(toward: CGPoint(x: point.x - notch.midX, y: max(notch.maxY - point.y, 0)))
        } else {
            motion.lean(toward: nil)
        }
        if mouse == .touching, was != .touching { touched() }
        if mouse != .touching, was == .touching { letGo() }
    }

    private func touched() {
        guard !Snapshots.requested, Prefs.shared.settings.openOnHover, NSEvent.pressedMouseButtons == 0 else { return }
        if model.hasNotch {
            makeRoom(for: model.closedSize)
            motion.swell(model.closedSize, true)
        }
        hoverWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.model.isOpen else { return }
            self.hoverWork = nil
            if self.rect(for: self.model.closedSize).insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) {
                self.open(self.model.firstTab)
            } else {
                self.letGo()
            }
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Prefs.shared.settings.hoverDelay, execute: work)
    }

    private func letGo() {
        guard !model.isOpen else { return }
        hoverWork?.cancel()
        hoverWork = nil
        if model.hasNotch { motion.swell(model.closedSize, false) }
    }

    /// How far around the closed notch the mouse is felt.
    private var nearbyRect: NSRect {
        let reach = model.hasNotch && Prefs.shared.settings.leans ? NotchShape.Reach.range : 1
        return rect(for: model.closedSize).insetBy(dx: -reach, dy: -reach)
    }

    /// Only while closed. Open, the panel has its own way of telling when the mouse has gone.
    private func listenNearby() {
        guard !Snapshots.requested, !model.isOpen else { return }
        let target = nearbyRect.intersection(screen?.frame ?? nearbyRect).integral
        if nearby.frame != target { nearby.setFrame(target, display: false) }
        if !nearby.isVisible {
            // Closed under the mouse, it stays closed until the mouse has left and come back.
            mouse = rect(for: model.closedSize).insetBy(dx: 0, dy: -1).contains(NSEvent.mouseLocation) ? .touching : .away
            nearby.orderFrontRegardless()
        }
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
        if inside || busy || pickingColor || model.byKeyboard || Snapshots.requested {
            outsideSince = nil
        } else if let since = outsideSince {
            if Date().timeIntervalSince(since) > Prefs.shared.settings.closeDelay { close() }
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
        if model.isOpen, model.byKeyboard, !pickingColor { close() }
    }

    /// The system's magnifying glass, for taking the accent from anything on the screen.
    func pickColor() {
        guard !pickingColor else { return }
        pickingColor = true
        NSColorSampler().show { color in
            MainActor.assumeIsolated {
                let me = NotchController.shared
                me.pickingColor = false
                if let color { Prefs.shared.settings.customColor = Palette.hex(color) }
                // The mouse is somewhere else by now, so it waits for a click elsewhere or escape instead.
                guard me.model.isOpen else { return }
                me.model.byKeyboard = true
                me.panel.makeKeyAndOrderFront(nil)
            }
        }
    }

    // MARK: Geometry

    func rect(for size: CGSize) -> NSRect {
        let frame = (screen ?? NSScreen.main)?.frame ?? .zero
        return NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height)
    }

    /// The window grows before the shape does and shrinks once it has come to rest, so the shape always has
    /// room to overshoot and the window never covers more of the screen than it has to.
    func makeRoom(for size: CGSize) {
        setWindow(CGSize(width: max(size.width, model.outline.width), height: max(size.height, model.outline.height)), margin: 64)
    }

    /// These keep the window at the tallest one's size, so that going from one to another doesn't resize it: that means
    /// waiting for the system, right as the glass starts to move. Clicks go through the part that's clear. The shelf
    /// isn't one of them, so nothing clear is in the way of what's dragged out of it.
    private func sharesRoom(_ tab: Tab) -> Bool { !incomingDrag && (tab == .home || tab == .clipboard || tab == .system || tab == .settings) }
    private var sharedRoom: CGSize { model.openSize(for: .clipboard) }

    private func settle() {
        if model.isOpen {
            if sharesRoom(model.tab) { setWindow(sharedRoom, margin: 64) } else { setWindow(model.openSize, margin: 30) }
            return
        }
        // Closed: ready for the next time, back on home.
        if model.surfaced || model.glassy { instantly { model.glassy = false; model.surfaced = false; model.tab = .home } }
        // Leaning towards the mouse it may have to again at any moment, so it keeps its room.
        if mouse != .near, !hoverPending { goHome() }
    }

    private func instantly(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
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
        listenNearby()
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
