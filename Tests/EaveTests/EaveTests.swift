import AppKit
import SwiftUI
import Testing
@testable import Eave

@Suite struct CalculatorTests {
    @Test(arguments: [
        ("2+2", "4"), ("2 + 3 * 4", "14"), ("(2+3)*4", "20"), ("2^10", "1,024"), ("-3^2", "-9"), ("10/4", "2.5"), ("15% of 240", "36"),
        ("200 + 10%", "220"), ("200 - 10%", "180"), ("sqrt(144)", "12"), ("1,200 * 2", "2,400"), ("3x4", "12"), ("2(3+4)", "14"),
        ("5!", "120"), ("0.1+0.2", "0.3"), ("(1+2", "3"), ("2*pi", "6.28318530718"),
        ("10 km to miles", "6.2137 mi"), ("72 f in c", "22.2222 °C"), ("5 lb to kg", "2.268 kg"),
    ])
    func answers(_ sum: String, _ expected: String) { #expect(Calculator.answer(sum) == expected) }

    @Test(arguments: ["", "42", "chrome", "2+", "1/0", "((((", "e", "xcode", "3d", "10 km to kg", "x", "f(2)", "1..2+3", "2024-report.pdf"])
    func ignores(_ text: String) { #expect(Calculator.answer(text) == nil) }

    @Test func survivesDeepNesting() { #expect(Calculator.answer(String(repeating: "(", count: 5000) + "1+1") == nil) }
}

@Suite struct FuzzyTests {
    private func best(_ query: String, _ names: [String]) -> String? {
        names.compactMap { n in Fuzzy.score(query, n).map { (n, $0) } }.max { $0.1 < $1.1 }?.0
    }

    @Test func ranking() {
        let apps = ["Google Chrome", "Visual Studio Code", "Spotify", "Speedtest", "Xcode", "System Settings", "Safari", "GitHub Desktop"]
        #expect(best("chrome", apps) == "Google Chrome")
        #expect(best("vsc", apps) == "Visual Studio Code")
        #expect(best("code", apps) == "Visual Studio Code")
        #expect(best("xc", apps) == "Xcode")
        #expect(best("spot", apps) == "Spotify")
        #expect(best("git desk", apps) == "GitHub Desktop")
        #expect(best("hub", apps) == "GitHub Desktop")
        #expect(best("zzz", apps) == nil)
    }

    @Test func accents() { #expect(Fuzzy.score("resume", "Résumé.pdf") != nil) }
}

@MainActor @Suite struct SearchTests {
    @Test func addresses() {
        #expect(SearchModel.address("github.com")?.absoluteString == "https://github.com")
        #expect(SearchModel.address("localhost:3000")?.absoluteString == "http://localhost:3000")
        #expect(SearchModel.address("report.pdf") == nil)
        #expect(SearchModel.address("hello world.com") == nil)
        #expect(SearchModel.address("file:///etc/passwd") == nil)
    }

    @Test func findsFiles() {
        // Every home folder has this one.
        #expect(FileSearch.find("documents").contains { $0.path == NSHomeDirectory() + "/Documents" })
    }

    @Test func noise() {
        #expect(FileSearch.isNoise(NSHomeDirectory() + "/Library/Caches/x"))
        #expect(FileSearch.isNoise(NSHomeDirectory() + "/code/node_modules/x/y.js"))
        #expect(!FileSearch.isNoise(NSHomeDirectory() + "/Documents/plan.pdf"))
    }

    @Test func groupsHelpers() {
        #expect(ProcessSampler.group("/Applications/A.app/Contents/Frameworks/B.app/Contents/MacOS/B") == "/Applications/A.app")
        #expect(ProcessSampler.group("/usr/sbin/cupsd") == "/usr/sbin/cupsd")
    }
}

/// Uses clipboards of its own, never the real one.
@MainActor @Suite(.serialized) struct ClipboardTests {
    private func board() -> NSPasteboard { let b = NSPasteboard.withUniqueName(); b.clearContents(); return b }

    @Test func readsTextAndLinks() {
        let b = board()
        b.setString("hello there", forType: .string)
        #expect(ClipboardStore.shared.read(b)?.kind == .text)
        b.clearContents()
        b.setString("https://nathanham.tech/games", forType: .string)
        #expect(ClipboardStore.shared.read(b)?.kind == .link)
    }

    @Test func skipsPasswordsAndBlanks() {
        let b = board()
        b.setString("hunter2", forType: .string)
        b.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        #expect(ClipboardStore.shared.read(b) == nil)
        b.clearContents()
        b.setString("  \n ", forType: .string)
        #expect(ClipboardStore.shared.read(b) == nil)
    }

    @Test func roundTrips() throws {
        let b = board(), c = board()
        b.setString("styled", forType: .string)
        b.setData(Data("<b>styled</b>".utf8), forType: .html)
        let item = try #require(ClipboardStore.shared.read(b))
        ClipboardStore.shared.write(item, to: c)
        #expect(c.string(forType: .string) == "styled")
        #expect(c.data(forType: .html) == Data("<b>styled</b>".utf8))

        b.clearContents()
        b.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL])
        let file = try #require(ClipboardStore.shared.read(b))
        #expect(file.kind == .files)
        ClipboardStore.shared.write(file, to: c)
        #expect((c.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.path == "/etc/hosts")
    }

    @Test func keepsImages() throws {
        let b = board(), c = board()
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 6, bitsPerSample: 8, samplesPerPixel: 4,
                                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        b.setData(rep.representation(using: .png, properties: [:]), forType: .png)
        let item = try #require(ClipboardStore.shared.read(b))
        #expect(item.kind == .image && item.text == "Image, 8 × 6")
        ClipboardStore.shared.write(item, to: c)
        #expect(c.data(forType: .png) != nil)
    }

    @Test func orderPinsAndLimit() {
        let store = ClipboardStore.shared
        store.items.forEach(store.remove)
        for i in 0..<(ClipboardStore.limit + 5) { store.add(ClipItem(kind: .text, text: "item \(i)", key: "text:item \(i)")) }
        #expect(store.items.count == ClipboardStore.limit)
        #expect(store.items.first?.text == "item \(ClipboardStore.limit + 4)")
        // Copying something old again moves it up instead of repeating it.
        store.add(ClipItem(kind: .text, text: "item 100", key: "text:item 100"))
        #expect(store.items.count == ClipboardStore.limit && store.items.first?.text == "item 100")
        store.togglePin(store.items[50])
        let pinned = store.matching("").first
        #expect(pinned?.pinned == true)
        #expect(store.matching("item 100").contains { $0.text == "item 100" })
        store.clear()
        #expect(store.items.count == 1 && store.items.first?.id == pinned?.id)
    }

    @Test func shelfHoldsFilesWithoutMovingThem() throws {
        let shelf = ShelfStore.shared
        shelf.clear()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("eave-\(UUID()).txt")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let b = board()
        b.writeObjects([file as NSURL])
        #expect(shelf.add(from: b))
        #expect(shelf.add(from: b))
        #expect(shelf.items.count == 1)
        b.clearContents()
        b.setString("a note", forType: .string)
        #expect(shelf.add(from: b))
        #expect(shelf.items.map(\.kind) == [.file, .text])
        shelf.clear()
        #expect(shelf.items.isEmpty && FileManager.default.fileExists(atPath: file.path))
    }
}

/// The outline's movement, checked in numbers: how far it overshoots, that it always arrives, and that interrupting it is smooth.
@MainActor @Suite struct MotionTests {
    private let closed = CGSize(width: 272, height: 33.5)

    private func run(_ m: Motion, seconds: Double) -> (width: ClosedRange<Double>, height: ClosedRange<Double>, bulge: ClosedRange<Double>, biggestStep: Double) {
        var widths = [m.width.value], heights = [m.height.value], bulges = [m.bulge.value], step = 0.0
        for _ in 0..<Int(seconds * 120) {
            let before = m.width.value
            m.advance(by: 1.0 / 120)
            step = max(step, abs(m.width.value - before))
            widths.append(m.width.value); heights.append(m.height.value); bulges.append(m.bulge.value)
        }
        return (widths.min()!...widths.max()!, heights.min()!...heights.max()!, bulges.min()!...bulges.max()!, step)
    }

    @Test(arguments: [152.0, 336, 272, 450]) func opensAndCloses(_ content: Double) {
        let open = CGSize(width: 750, height: 33.5 + content), m = Motion(view: NSView())
        m.rest(at: closed)
        m.pour(to: open)
        let opening = run(m, seconds: 1.6)
        #expect(m.isResting && abs(m.width.value - 750) < 0.5 && abs(m.height.value - open.height) < 0.5)
        // Swings past a little, but stays inside the 64 points of room the window leaves.
        #expect(opening.width.upperBound > 753 && opening.width.upperBound < 782)
        #expect(opening.height.upperBound + opening.bulge.upperBound < open.height + 64)
        #expect(opening.bulge.upperBound > 14 && opening.bulge.lowerBound < -4)

        m.retract(to: closed)
        let closing = run(m, seconds: 1)
        #expect(m.isResting)
        // Never visibly narrower or shorter than the notch it's going back into.
        #expect(closing.width.lowerBound > 268 && closing.height.lowerBound > 31)
    }

    @Test(arguments: [0.03, 0.1, 0.2, 0.4]) func closesSmoothlyHalfway(_ moment: Double) {
        let m = Motion(view: NSView())
        m.rest(at: closed)
        m.pour(to: CGSize(width: 700, height: 185))
        _ = run(m, seconds: moment)
        m.retract(to: closed)
        let closing = run(m, seconds: 1.2)
        #expect(m.isResting && closing.width.lowerBound > 262 && closing.biggestStep < 60)
    }
}

/// The closed notch leaning towards the mouse.
@MainActor @Suite struct ReachTests {
    private let frame = CGRect(x: 100, y: 0, width: 272, height: 33.5)

    private var still: CGRect { NotchShape(flare: 6, corner: 11).path(in: frame).boundingRect }

    private func path(_ x: Double, _ y: Double) -> Path { NotchShape(flare: 6, corner: 11, reach: .init(toward: CGPoint(x: x, y: y), from: frame.size)).path(in: frame) }

    private func outline(_ x: Double, _ y: Double) -> CGRect { path(x, y).boundingRect }

    @Test func leansTowardsTheMouseOnly() {
        let down = outline(0, 60)
        #expect(down.maxY > still.maxY + 3 && abs(down.minX - still.minX) < 0.5 && abs(down.maxX - still.maxX) < 0.5)
        // Just outside each side, below the corners that flare out at the top.
        let left = CGPoint(x: 103, y: 18), right = CGPoint(x: 369, y: 18)
        #expect(path(-160, 16).contains(left) && !path(-160, 16).contains(right))
        #expect(path(160, 16).contains(right) && !path(160, 16).contains(left))
    }

    @Test(arguments: [1.0, 4, 10, 20, 40, 79, 109]) func neverGetsToTheMouse(_ distance: Double) {
        let bottom = outline(0, 33.5 + distance).maxY
        #expect(bottom < 33.5 + distance && bottom <= 33.5 + NotchShape.Reach.most && bottom >= 33.4)
    }

    @Test func farAwayOrInsideNothingHappens() {
        for (x, y) in [(0.0, 33.5 + 111), (-300, 20), (0, 15)] { #expect(abs(outline(x, y).maxY - still.maxY) < 0.01) }
    }

    /// It once moved only what was near the mouse, which looked like a spike.
    @Test func bringsTheWholeNotchAlong() {
        // The underside, a tenth of the way in from each end and in the middle.
        func drop(_ mouse: Double, at x: Double) -> Double {
            let shape = path(mouse, 65)
            var y = 33.0
            while shape.contains(CGPoint(x: x, y: y)) { y += 0.1 }
            return y - 33.5
        }
        let middle = drop(0, at: 236)
        #expect(middle > 14 && drop(0, at: 132) > middle * 0.3 && drop(0, at: 340) > middle * 0.3)
        // Off to one side, the other still comes a little.
        #expect(drop(-80, at: 156) > 14 && drop(-80, at: 316) > 2)
    }

    /// The side once leapt out as the mouse went past the corner. Speeds are in points a second, 1500 being a flick.
    @Test(arguments: [150.0, 400, 1500]) func neverJolts(_ speed: Double) {
        let m = Motion(view: NSView()), size = CGSize(width: 272, height: 33.5)
        m.rest(at: size)
        var boxes: [CGRect] = []
        for i in 0..<Int((500 / speed + 1) * 120) {
            let x = -250 + speed * Double(i) / 120
            m.lean(toward: x < 246 ? CGPoint(x: x, y: 60) : nil)
            m.advance(by: 1.0 / 120)
            let reach = NotchShape.Reach(along: m.along.value, pull: CGVector(dx: m.pullX.value, dy: m.pullY.value))
            boxes.append(NotchShape(flare: 6, corner: 11, reach: reach).path(in: frame).boundingRect)
        }
        for side in [\CGRect.minX, \.maxX, \.maxY] {
            let at = boxes.map { $0[keyPath: side] }
            let jolts = zip(zip(at, at.dropFirst()), at.dropFirst(2)).map { abs($0.0 - 2 * $0.1 + $1) }
            #expect(jolts.max()! < 0.3)
        }
    }

    /// The notch in the screen is black too, so any of it left uncovered would show as a crease in the bubble.
    @Test func coversTheRealNotch() {
        let r = CGRect(x: 0, y: 0, width: 197, height: 33)
        for x in stride(from: -200.0, through: 200, by: 10) {
            for y in stride(from: 0.0, through: 140, by: 10) {
                let shape = NotchShape(flare: 6, corner: 11, reach: .init(toward: CGPoint(x: x, y: y), from: r.size)).path(in: r)
                for degrees in stride(from: 0.0, through: 90, by: 15) {
                    let a = degrees * .pi / 180, across = 9.4 * cos(a), down = 23 + 9.4 * sin(a)
                    #expect(shape.contains(CGPoint(x: 16 - across, y: down)) && shape.contains(CGPoint(x: 181 + across, y: down)), "mouse at \(x), \(y)")
                }
            }
        }
    }

    @Test func staysStuckToTheScreen() {
        for x in [-150.0, 0, 150] { let shape = outline(x, 2); #expect(shape.minY == 0) }
    }

    /// It once sprang out and wobbled, which felt harsh.
    @Test func leansGently() {
        let m = Motion(view: NSView())
        m.rest(at: CGSize(width: 272, height: 33.5))
        let asked = NotchShape.Reach(toward: CGPoint(x: 0, y: 70), from: CGSize(width: 272, height: 33.5)).pull.dy
        var last = 0.0, fastest = 0.0, furthest = 0.0
        for i in 0..<360 {
            m.lean(toward: i < 180 ? CGPoint(x: 0, y: 70) : nil)
            m.advance(by: 1.0 / 120)
            (fastest, furthest) = (max(fastest, abs(m.pullY.value - last)), max(furthest, m.pullY.value))
            last = m.pullY.value
        }
        // Little more than half a point a frame, never past where it's going, and never dented on the way back.
        #expect(asked > 15 && fastest < 0.65 && furthest > asked - 0.2 && furthest <= asked + 0.01 && last > -0.01 && last < 0.1)
    }

    @Test func followsAndLetsGo() {
        let m = Motion(view: NSView()), size = CGSize(width: 272, height: 33.5)
        func along(_ x: Double) -> Double { NotchShape.Reach(toward: CGPoint(x: x, y: 60), from: size).along }
        m.rest(at: size)
        m.lean(toward: CGPoint(x: 20, y: 60))
        #expect(m.along.value == along(20))  // straight at the mouse, not rolling in from somewhere else
        for x in 20...100 { m.lean(toward: CGPoint(x: x, y: 60)); m.advance(by: 1.0 / 120) }
        #expect(m.along.value < along(100))  // a little behind
        for _ in 0..<240 { m.advance(by: 1.0 / 120) }
        #expect(m.isResting && abs(m.along.value - along(100)) < 0.002 && m.pullY.value > 10)
        m.lean(toward: nil)
        for _ in 0..<240 { m.advance(by: 1.0 / 120) }
        #expect(m.isResting && abs(m.pullY.value) < 0.1)
    }
}

/// The one text field, which sits on top of the panel instead of inside it.
@MainActor @Suite(.serialized) struct TypistTests {
    private let container = NotchContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
    private let place = CGRect(x: 30, y: 20, width: 500, height: 22)
    private var panel: NotchPanel { NotchController.shared.panel }

    init() { panel.contentView = container }

    private final class Typed { var text = "" }

    private func begin(_ id: UUID, _ typed: Typed, text: String = "", focus: Bool = true) {
        Typist.shared.begin(for: id, text: text, prompt: "Search", font: .systemFont(ofSize: 13), at: place, focus: focus) { typed.text = $0 }
    }

    private func press(_ keys: String) { (panel.firstResponder as? NSTextView)?.insertText(keys, replacementRange: NSRange(location: NSNotFound, length: 0)) }

    @Test func hearsTheVeryFirstKey() {
        let id = UUID(), typed = Typed()
        begin(id, typed)
        #expect(!Typist.shared.settled && Typist.shared.typing)
        for key in "note" { press(String(key)) }
        #expect(typed.text == "note")
        Typist.shared.end(for: id)
    }

    @Test func hearsNothingOnceItsTabIsGone() {
        let id = UUID(), typed = Typed()
        begin(id, typed)
        press("a")
        Typist.shared.end(for: id)
        press("b")
        #expect(typed.text == "a" && !Typist.shared.typing && container.subviews.isEmpty && !(panel.firstResponder is NSTextView))
    }

    @Test func waitsForAClickWhenOpenedWithTheMouse() {
        let id = UUID(), typed = Typed()
        begin(id, typed, focus: false)
        press("a")
        #expect(typed.text.isEmpty && !Typist.shared.typing && container.subviews.count == 1)
        Typist.shared.end(for: id)
    }

    @Test func passesFromOneTabToTheNext() {
        let first = UUID(), second = UUID(), old = Typed(), new = Typed()
        begin(first, old)
        press("a")
        begin(second, new)
        Typist.shared.end(for: first)  // on its way out, and late to say so
        press("b")
        #expect(old.text == "a" && new.text == "b" && Typist.shared.owner == second)
        Typist.shared.show("", for: second)  // cleared with escape
        press("c")
        #expect(new.text == "c")
        Typist.shared.show("notes", for: second)  // from a link
        press("!")
        #expect(new.text == "notes!")
        Typist.shared.end(for: second)
    }
}

/// The panel once drifted sideways, and under the notch, whenever its window changed size.
@MainActor @Suite struct CenteringTests {
    @Test func contentStaysInTheMiddle() {
        let container = NotchContainer(frame: .zero), content = NSView(frame: NSRect(x: 0, y: 0, width: 820, height: 700))
        container.content = content
        for (width, height) in [(272.0, 34.0), (828, 250), (760, 216), (828, 434), (760, 400), (198, 34), (326, 98), (828, 276)] {
            container.setFrameSize(NSSize(width: width, height: height))
            #expect(content.frame.midX == width / 2 && content.frame.maxY == height)
        }
    }

    @Test func tabsFitBesideTheNotch() {
        // The same type and spacing as TopBar, with room to spare beside a notch a little wider than this Mac's 185 points.
        let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .bold)
        let tabs = Tab.main.map { ($0.rawValue as NSString).size(withAttributes: [.font: font]).width + 16 }.reduce(0, +) + 3
        #expect(NotchModel.openFlare + 10 + tabs + 10 < (NotchModel.openWidth - 200) / 2)
    }
}

@Suite @MainActor struct Shortcut {
    @Test func knowsWhenSpotlightHasCommandSpace() {
        func entry(_ on: Int, _ key: Int, _ modifiers: Int) -> [String: Any] { ["64": ["enabled": on, "value": ["parameters": [65535, key, modifiers], "type": "standard"]] as [String: Any]] }
        #expect(HotKey.spotlightHasCommandSpace(nil))  // a new Mac
        #expect(HotKey.spotlightHasCommandSpace([:]))
        #expect(HotKey.spotlightHasCommandSpace(entry(1, 49, 1_048_576)))
        #expect(!HotKey.spotlightHasCommandSpace(entry(0, 49, 1_048_576)))  // turned off
        #expect(!HotKey.spotlightHasCommandSpace(entry(1, 49, 524_288)))  // moved to option-space
    }
}
