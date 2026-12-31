import AppKit
import QuartzCore

/// `Eave --benchmark [nearby switch [keys] home clipboard shelf system settings]` opens and closes the real panel over and over with made-up contents, and prints how smoothly
/// it went: frames that came late, how long the app kept each one waiting, and the processor time it all took.
@MainActor
enum Benchmark {
    nonisolated static var requested: Bool { CommandLine.arguments.contains("--benchmark") }

    private static let meter = Meter()

    static func run() {
        let notch = NotchController.shared
        notch.panel.ignoresMouseEvents = true
        Task {
            Samples.fill()
            AppIndex.shared.refresh()
            // As long a history as there can be.
            for i in 0..<180 { ClipboardStore.shared.add(ClipItem(kind: .text, text: "Something copied a while ago, number \(i)", app: "Notes", key: "more \(i)")) }
            try? await Task.sleep(for: .seconds(2))
            let wanted = CommandLine.arguments.compactMap(Tab.init)
            let only = CommandLine.arguments.contains("nearby") || CommandLine.arguments.contains("switch")
            if wanted.isEmpty, !only {
                await measure("closed, music playing", seconds: 4, frames: false) {}
                Music.shared.pauseSample()
                try? await Task.sleep(for: .seconds(1))
                await measure("closed, quiet", seconds: 4, frames: false) {}
                Music.shared.resumeSample()
                try? await Task.sleep(for: .seconds(1))
                await circle(notch)
            }
            if CommandLine.arguments.contains("nearby") { for _ in 0..<3 { await circle(notch) } }
            if wanted.isEmpty && !only || CommandLine.arguments.contains("switch") {
                // As with a click. From the keyboard, the clipboard also starts a text field.
                let keys = CommandLine.arguments.contains("keys")
                notch.open(.home, byKeyboard: keys)
                try? await Task.sleep(for: .seconds(1))
                for _ in 0..<5 {
                    for tab in [Tab.clipboard, .home] {
                        await measure("switch to \(tab.rawValue)", seconds: 0.6) { notch.open(tab, byKeyboard: keys) }
                        try? await Task.sleep(for: .seconds(0.4))
                    }
                }
                notch.close()
                try? await Task.sleep(for: .seconds(1))
            }
            for tab in wanted.isEmpty && !only ? [Tab.home, .clipboard, .system] : wanted {
                // The first time builds things that are kept afterwards, so it's counted by itself.
                for (name, rounds) in [("first", 1), ("next 5", 5)] {
                    for _ in 0..<rounds {
                        await measure("open \(tab.rawValue), \(name)", seconds: 0.7) { notch.open(tab, byKeyboard: true) }
                        try? await Task.sleep(for: .seconds(0.5))
                        await measure("close \(tab.rawValue), \(name)", seconds: 0.5) { notch.close() }
                        try? await Task.sleep(for: .seconds(0.4))
                    }
                }
            }
            meter.report()
            NSApp.terminate(nil)
        }
    }

    /// Leads the notch around as a mouse would.
    private static func circle(_ notch: NotchController) async {
        let spot = notch.rect(for: NotchModel.shared.closedSize)
        meter.begin("mouse nearby", frames: true)
        for i in 0..<180 {
            let turn = Double(i) / 30
            notch.mouseMoved(to: NSPoint(x: spot.midX + cos(turn) * (spot.width / 2 + 30), y: spot.minY - 10 - abs(sin(turn)) * 30))
            try? await Task.sleep(for: .milliseconds(16))
        }
        meter.end()
        notch.mouseMoved(to: .zero)
    }

    private static func measure(_ name: String, seconds: Double, frames: Bool = true, _ action: () -> Void) async {
        meter.begin(name, frames: frames)
        action()
        try? await Task.sleep(for: .seconds(seconds))
        meter.end()
    }

    @MainActor
    private final class Meter: NSObject {
        private struct Tally { var frames = 0, late = 0, worst = 0.0, longest = 0.0, busy = 0.0, cpu = 0.0, seconds = 0.0 }
        private var tallies: [String: Tally] = [:], order: [String] = []
        private var tally = Tally(), name = ""
        private var link: CADisplayLink?, last = 0.0, woke = 0.0, began = 0.0, cpu = 0.0
        private var observer: CFRunLoopObserver?

        func begin(_ name: String, frames: Bool) {
            self.name = name
            tally = Tally()
            last = 0
            began = CACurrentMediaTime()
            woke = began
            cpu = Self.processorTime()
            // How long the main thread works between rests. Longer than a frame, and that frame is late.
            let activities: CFRunLoopActivity = [.afterWaiting, .beforeWaiting]
            observer = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, CFIndex.max) { _, activity in
                MainActor.assumeIsolated { Benchmark.meter.turned(activity) }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            guard frames else { return }
            link = NotchController.shared.panel.contentView?.displayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }

        private func turned(_ activity: CFRunLoopActivity) {
            let now = CACurrentMediaTime()
            if activity == .afterWaiting { woke = now; return }
            tally.busy += now - woke
            tally.longest = max(tally.longest, now - woke)
        }

        @objc private func tick(_ link: CADisplayLink) {
            defer { last = link.timestamp }
            guard last > 0 else { return }
            let gap = link.timestamp - last
            tally.frames += 1
            tally.worst = max(tally.worst, gap)
            tally.late += max(Int((gap / link.duration).rounded()) - 1, 0)
        }

        func end() {
            link?.invalidate()
            link = nil
            if let observer { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
            var sum = tallies[name] ?? Tally()
            if tallies[name] == nil { order.append(name) }
            sum.frames += tally.frames
            sum.late += tally.late
            sum.worst = max(sum.worst, tally.worst)
            sum.longest = max(sum.longest, tally.longest)
            sum.busy += tally.busy
            sum.cpu += Self.processorTime() - cpu
            sum.seconds += CACurrentMediaTime() - began
            tallies[name] = sum
        }

        func report() {
            func pad(_ text: String, _ width: Int) -> String { String(repeating: " ", count: max(width - text.count, 0)) + text }
            func ms(_ seconds: Double) -> String { String(format: "%.1f ms", seconds * 1000) }
            print("".padding(toLength: 26, withPad: " ", startingAt: 0) + pad("frames", 8) + pad("missed", 8) + pad("worst gap", 12) + pad("longest work", 14) + pad("work/frame", 12) + pad("processor", 11))
            for name in order {
                guard let t = tallies[name] else { continue }
                print(name.padding(toLength: 26, withPad: " ", startingAt: 0) + pad("\(t.frames)", 8) + pad("\(t.late)", 8) + pad(ms(t.worst), 12) + pad(ms(t.longest), 14)
                    + pad(t.frames > 0 ? ms(t.busy / Double(t.frames)) : "-", 12) + pad(String(format: "%.2f%%", t.cpu / t.seconds * 100), 11))
            }
        }

        private static func processorTime() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        }
    }
}
