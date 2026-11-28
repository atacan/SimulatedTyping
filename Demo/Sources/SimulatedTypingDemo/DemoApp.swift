import AppKit
import SimulatedTyping
import SwiftUI

@main
struct DemoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = DemoModel()

    var body: some Scene {
        WindowGroup("SimulatedTyping Demo") {
            ContentView(model: model)
                .frame(minWidth: 860, minHeight: 640)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable with `swift run`.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct ContentView: View {
    @Bindable var model: DemoModel

    var body: some View {
        HSplitView {
            controls
                .frame(minWidth: 380, idealWidth: 420, maxWidth: 480)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("In-app target").font(.headline)
                    Spacer()
                    Button("Clear") { model.clearTextView() }
                }
                TypingTargetView(model: model)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
            }
            .padding()
            .frame(minWidth: 360)
        }
        .safeAreaInset(edge: .bottom) { statusBar }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshTrust()
        }
    }

    private var controls: some View {
        Form {
            Section("Scenario") {
                Picker("Scenario", selection: $model.scenario) {
                    ForEach(Scenario.all) { Text($0.name).tag($0) }
                }
                .labelsHidden()
                LabeledContent("Do") { Text(model.scenario.steps).frame(maxWidth: .infinity, alignment: .leading) }
                LabeledContent("Expect") { Text(model.scenario.expect).frame(maxWidth: .infinity, alignment: .leading) }
                HStack {
                    Button("Run") { model.runScenario() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.isRunning)
                    Button(model.isPaused ? "Resume" : "Pause") { model.togglePause() }
                        .disabled(!model.isRunning)
                    Button("Flush") { model.flush() }
                        .disabled(!model.isRunning)
                    Button("Cancel") { model.cancel() }
                        .disabled(!model.isRunning)
                    Spacer()
                    Button("Check clipboard") { model.checkClipboard() }
                        .disabled(model.isRunning)
                }
                if !model.verdict.isEmpty {
                    Text(model.verdict)
                        .foregroundStyle(model.verdict.hasPrefix("✓") ? .green : model.verdict.hasPrefix("✗") ? .red : .secondary)
                        .textSelection(.enabled)
                }
            }

            Section("Text") {
                TextEditor(text: $model.text)
                    .font(.body.monospaced())
                    .frame(height: 70)
                Picker("Type into", selection: $model.destination) {
                    ForEach(Destination.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if model.destination == .frontmostApp, !model.isTrusted {
                    HStack {
                        Label("Accessibility access needed", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Request…") { model.requestTrust() }
                    }
                }
            }

            Section("Typing") {
                Picker("Speed", selection: $model.speedChoice) {
                    ForEach(SpeedChoice.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if model.speedChoice == .custom {
                    LabeledSlider("Words per minute", value: $model.customWPM, in: 20...1500, format: "%.0f")
                    LabeledSlider("Variability", value: $model.customVariability, in: 0...0.6, format: "%.2f")
                }
                LabeledSlider("Accuracy", value: $model.accuracy, in: 0.7...1, format: "%.2f")
                Toggle("Fixed seed", isOn: $model.useSeed)
                if model.useSeed {
                    TextField("Seed", value: $model.seed, format: .number.grouping(.never))
                }
                Toggle("Time cap", isOn: $model.useTimeCap)
                if model.useTimeCap {
                    LabeledSlider("Seconds", value: $model.timeCapSeconds, in: 0.2...30, format: "%.1f")
                }
                Picker("Held modifiers", selection: $model.modifierPolicy) {
                    Text("Override").tag(ModifierPolicy.override)
                    Text("Wait for release").tag(ModifierPolicy.waitForRelease)
                }
            }

            Section("Sound") {
                Toggle("Key sounds", isOn: $model.soundEnabled)
                Picker("Preset", selection: $model.preset) {
                    Text("Soft laptop").tag(KeySoundPreset.softLaptop)
                    Text("Mechanical").tag(KeySoundPreset.mechanical)
                    Text("Typewriter").tag(KeySoundPreset.typewriter)
                }
                LabeledSlider("Volume", value: $model.volume, in: 0...1, format: "%.2f")
                Toggle("Mute", isOn: $model.isMuted)
            }

            Section("Rate test") {
                LabeledSlider("Milliseconds per key", value: $model.rateTestMilliseconds, in: 1...40, format: "%.0f")
            }
        }
        .formStyle(.grouped)
    }

    private var statusBar: some View {
        HStack {
            if model.isRunning { ProgressView().controlSize(.small) }
            Text(model.status)
                .lineLimit(2)
            Spacer()
            Text("\(model.keyCount) keys · \(model.backspaceCount) backspaces")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, format: String) {
        self.title = title
        self._value = value
        self.range = range
        self.format = format
    }

    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range)
                Text(String(format: format, value))
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }
}

/// An `NSTextView` the in-app output types into.
struct TypingTargetView: NSViewRepresentable {
    let model: DemoModel

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        if let textView = scrollView.documentView as? NSTextView {
            textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.isAutomaticDashSubstitutionEnabled = false
            textView.isAutomaticSpellingCorrectionEnabled = false
            textView.isAutomaticTextReplacementEnabled = false
            textView.textContainerInset = NSSize(width: 6, height: 8)
            model.textView = textView
        }
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}
}
