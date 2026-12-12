#if DEBUG
import Darwin
import SwiftUI

struct DebugControls: ViewModifier {
    let repository: NotesRepository
    let study: StudyRepository
    let modelManager: LocalModelViewModel
    @Binding var selection: AppTab
    @Binding var showScan: Bool
    @Binding var showModels: Bool
    @Binding var path: NavigationPath
    @State private var didHandleLaunchCommand = false
    @State private var clickObserver: CLIClickObserver?

    func body(content: Content) -> some View {
        content
            .task { await handleLaunchCommand() }
            .onDisappear { clickObserver = nil }
    }

    @MainActor
    private func handleLaunchCommand() async {
        guard !didHandleLaunchCommand else { return }
        didHandleLaunchCommand = true
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "--konspekt"),
              args.indices.contains(flag + 1) else { return }
        let command = args[flag + 1]
        switch command {
        case "scan-blocks":
            await DebugOCR.checkBlocks()
            return
        case "controls": registerCLIClicks()
        case "demo-photos":
            do { try repository.installDemoPhotos() }
            catch { print("Demo import failed", error) }
        case "library": selection = .library
        case "study": selection = .study
        case "study-deck": openFirstDeck()
        case "study-session": startFirstSession()
        case "settings": selection = .settings
        case "scan": showScan = true
        case "model-scan-bench":
            await DebugModelRuns.scanBenchmark(prefix: args.dropFirst(flag + 2).first ?? "")
            return
        #if targetEnvironment(simulator)
        case "ocr-example":
            let id = DebugOCR.benchmarkExampleID
            if repository.note(id: id) != nil { path = NavigationPath(); path.append(id) }
        #endif
        case "models", "model-load", "model-check", "model-bench", "model-bench-adaptive", "model-prompt":
            selection = .settings
            showModels = true
        default:
            print("KONSPEKT_CLI error=unknown-command command=\(command)")
            return
        }
        print("KONSPEKT_CLI command=\(command)")
        if command == "model-prompt" {
            guard args.indices.contains(flag + 3), !args[flag + 3].isEmpty,
                  let model = LocalModel.available.first(where: { $0.id == args[flag + 2] }) else {
                print("KONSPEKT_PROMPT failed=expected-model-and-prompt")
                return
            }
            let maxTokens: Int
            if args.indices.contains(flag + 4) {
                guard let limit = Int(args[flag + 4]), (1...4096).contains(limit) else {
                    print("KONSPEKT_PROMPT failed=invalid-token-limit")
                    return
                }
                maxTokens = limit
            } else {
                maxTokens = MLXLocalModelRuntime.responseTokenLimit
            }
            await DebugModelRuns.prompt(model, prompt: args[flag + 3], maxTokens: maxTokens)
            return
        }
        if command == "model-bench" || command == "model-bench-adaptive" {
            guard args.indices.contains(flag + 2),
                  let model = LocalModel.available.first(where: { $0.id == args[flag + 2] }) else {
                print("KONSPEKT_BENCH failed=unknown-model")
                return
            }
            var mode: GPUDutyCycle.Mode = command == "model-bench" ? .fixed : .adaptive
            if command == "model-bench-adaptive", args.indices.contains(flag + 3) {
                guard let percent = Int(args[flag + 3]), (1...100).contains(percent) else {
                    print("KONSPEKT_BENCH failed=invalid-duty-percent")
                    return
                }
                mode = .target(percent: percent)
            }
            await DebugModelRuns.benchmark(model, mode: mode)
            return
        }
        guard command == "model-load" || command == "model-check" else { return }
        let modelID = args.indices.contains(flag + 2)
            ? args[flag + 2]
            : "mlx-community/Qwen3-1.7B-4bit"
        guard let model = LocalModel.available.first(where: { $0.id == modelID }) else {
            print("KONSPEKT_CLI error=unknown-model model=\(modelID)")
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        await modelManager.load(model)
        guard case .ready = modelManager.state else {
            if case let .failed(message) = modelManager.state {
                print("KONSPEKT_CLI load-error=\(message)")
            }
            return
        }
        print("KONSPEKT_CLI model=\(modelID) prepare_s=\(ProcessInfo.processInfo.systemUptime - start)")
        guard command == "model-check" else { return }
        let generationStart = ProcessInfo.processInfo.systemUptime
        await modelManager.test { chunk in
            print(chunk, terminator: "")
            fflush(stdout)
        }
        print()
        if let error = modelManager.testError {
            print("KONSPEKT_CLI generation-error=\(error)")
        } else if let response = modelManager.testResponse {
            print("KONSPEKT_CLI response_s=\(ProcessInfo.processInfo.systemUptime - generationStart) response=\(String(reflecting: response))")
        }
    }

    @MainActor
    private func registerCLIClicks() {
        let controls = [
            "library", "study", "study.deck.first", "study.session", "settings", "scan", "models", "done",
            "note.first", "model.load.1.7b", "model.load.2b", "model.check", "model.unload"
        ]
        clickObserver = CLIClickObserver(controls: controls) { control in
            await activateCLIControl(control)
        }
        print("KONSPEKT_CLI controls-ready")
    }

    @MainActor
    private func activateCLIControl(_ control: String) async {
        print("KONSPEKT_CLI click=\(control)")
        switch control {
        case "done":
            showModels = false
            showScan = false
            path = NavigationPath()
        case "model.load.1.7b", "model.load.2b":
            guard showModels else { return }
            let id = control == "model.load.2b" ? "mlx-community/Qwen3.5-2B-4bit" : "mlx-community/Qwen3-1.7B-4bit"
            if let model = LocalModel.available.first(where: { $0.id == id }) {
                await modelManager.load(model)
            }
        case "model.check":
            if showModels { await modelManager.test() }
        case "model.unload":
            if showModels { modelManager.unload() }
        default:
            guard !showModels, !showScan else { return }
            path = NavigationPath()
            switch control {
            case "library": selection = .library
            case "study": selection = .study
            case "settings": selection = .settings
            case "scan": showScan = true
            case "study.deck.first": openFirstDeck()
            case "study.session": startFirstSession()
            case "models":
                if selection == .settings { showModels = true }
            case "note.first":
                if selection == .library, let note = repository.notes.first {
                    path = NavigationPath()
                    path.append(note.id)
                }
            default: break
            }
        }
    }

    @MainActor
    private func openFirstDeck() {
        selection = .study
        guard let deck = study.decks.first else {
            print("KONSPEKT_CLI study-error=no-decks")
            return
        }
        path = NavigationPath()
        path.append(StudyDeckRoute(deckID: deck.id))
    }

    @MainActor
    private func startFirstSession() {
        selection = .study
        guard let deck = study.decks.first else {
            print("KONSPEKT_CLI study-error=no-decks")
            return
        }
        let cards = StudyMetrics.queue(for: deck)
        guard !cards.isEmpty else {
            print("KONSPEKT_CLI study-error=empty-queue")
            return
        }
        path = NavigationPath()
        path.append(StudySessionRoute(title: deck.title, cards: cards))
    }

}

final class CLIClickObserver {
    private let handler: @MainActor (String) async -> Void
    private static let prefix = "online.nandt.konspekt.cli."

    init(controls: [String], handler: @escaping @MainActor (String) async -> Void) {
        self.handler = handler
        let context = Unmanaged.passUnretained(self).toOpaque()
        for control in controls {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), context, { _, observer, name, _, _ in
                guard let observer, let name else { return }
                let receiver = Unmanaged<CLIClickObserver>.fromOpaque(observer).takeUnretainedValue()
                let control = String((name.rawValue as String).dropFirst(CLIClickObserver.prefix.count))
                Task { @MainActor in await receiver.handler(control) }
            }, (Self.prefix + control) as CFString, nil, .deliverImmediately)
        }
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque())
    }
}
#endif
