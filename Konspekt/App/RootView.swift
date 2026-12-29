import SwiftUI

enum AppTab: String, CaseIterable {
    case library = "Конспекты", study = "Учить", settings = "Настройки"
    var icon: String {
        switch self {
        case .library: "books.vertical"
        case .study: "rectangle.on.rectangle"
        case .settings: "gearshape"
        }
    }
}

struct RootView: View {
    @StateObject private var services = RootServices()

    var body: some View {
        RootContent(repository: services.repository, study: services.study, model: services.model,
                    modelManager: services.modelManager, summaryQueue: services.summaryQueue)
    }
}

@MainActor
private final class RootServices: ObservableObject {
    let repository: NotesRepository
    let study: StudyRepository
    let model: LocalModelSession
    let modelManager: LocalModelViewModel
    let summaryQueue: SummaryQueue

    init() {
        #if DEBUG
        if let directory = DebugOCR.testDirectory {
            repository = NotesRepository(directory: directory, includeExamples: false)
        } else {
            repository = NotesRepository()
        }
        #else
        repository = NotesRepository()
        #endif
        study = StudyRepository()
        #if DEMO
        do { try DemoLibrary.install(notes: repository, study: study) }
        catch { repository.openError = error.localizedDescription }
        #endif
        model = LocalModelSession()
        modelManager = LocalModelViewModel(model: model)
        summaryQueue = SummaryQueue(repository: repository, model: model)
    }
}

private struct RootContent: View {
    @ObservedObject var repository: NotesRepository
    @ObservedObject var study: StudyRepository
    @ObservedObject var model: LocalModelSession
    let modelManager: LocalModelViewModel
    @ObservedObject var summaryQueue: SummaryQueue
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AppTab = .library
    @AppStorage("introComplete") private var introComplete = false
    @State private var showIntro = false
    @State private var showScan = false
    @State private var showModels = false
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch selection {
                case .library: LibraryView(repository: repository, model: model) { id in path.append(id) }
                case .study: StudyView(study: study)
                case .settings: SettingsView(showModels: $showModels)
                }
            }
            .background(AppStyle.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    summaryBanner
                    AppTabBar(selection: $selection, showScan: $showScan)
                }
            }
            .navigationDestination(for: UUID.self) { id in
                NoteDetailView(noteID: id, repository: repository, study: study, model: model,
                               summaryQueue: summaryQueue, showModels: $showModels)
            }
            .navigationDestination(for: StudyDeckRoute.self) { route in
                DeckDetailView(deckID: route.deckID, repository: study)
            }
            .navigationDestination(for: StudySessionRoute.self) { route in
                StudySessionView(route: route, repository: study)
            }
        }
        .onAppear {
            guard !introComplete else { return }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--konspekt") || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
            #endif
            if repository.notes.isEmpty && RouterKey.read() == nil { showIntro = true }
            else { introComplete = true }
        }
        .fullScreenCover(isPresented: $showIntro) {
            WelcomeView {
                introComplete = true
                showIntro = false
            }
        }
        .sheet(isPresented: $showScan) {
            ScanView(model: model, subjects: repository.subjects) { pages, title, subject in
                let note = try repository.addScan(pages, title: title, subject: subject)
                #if DEBUG
                DebugOCR.logSavedScan(note)
                #endif
                selection = .library
                showScan = false
                path = NavigationPath()
                path.append(note.id)
            }
        }
        .sheet(isPresented: $showModels) {
            LocalModelSettingsView(viewModel: modelManager)
        }
        .tint(AppStyle.blue)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { startSummaries() }
            else { summaryQueue.pause() }
        }
        .task(id: shouldRestoreModel) {
            guard shouldRestoreModel else { return }
            await model.restoreInstalled()
            startSummaries()
        }
        .onChange(of: repository.notes) { startSummaries() }
        .onChange(of: model.canGenerate) { startSummaries() }
        .onChange(of: summaryQueue.isRunning) { startSummaries() }
        .onChange(of: summaryQueue.summaryErrors) { startSummaries() }
        .alert("Хранилище конспектов", isPresented: Binding(
            get: { repository.openError != nil },
            set: { if !$0 { repository.openError = nil } }
        )) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text(repository.openError ?? "")
        }
        #if DEBUG
        .modifier(DebugControls(
            repository: repository, study: study, modelManager: modelManager, selection: $selection,
            showScan: $showScan, showModels: $showModels, path: $path
        ))
        #endif
    }

    @ViewBuilder
    private var summaryBanner: some View {
        let active = summaryQueue.activeSummary.flatMap { repository.note(id: $0.noteID) }
        let waiting = summaryQueue.pending.filter { $0.id != active?.id }
        if let note = active ?? waiting.first {
            let queueCount = "В очереди: \(waiting.count)"
            let label: String = switch (active, waiting.isEmpty) {
            case (nil, _) where model.isRestoring: "Подготовка модели…"
            case (nil, _) where model.state == .idle: "Выбрать модель для конспекта"
            case (nil, _): queueCount
            case (_, true): "Готовим конспект"
            case (_, false): "Готовим конспект · \(queueCount)"
            }
            Button { path = NavigationPath(); path.append(note.id) } label: {
                Label(label, systemImage: active == nil ? "clock" : "hourglass")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .padding(10)
                    .frame(maxWidth: .infinity)
            }
            .background(AppStyle.paleBlue)
        }
    }

    private var shouldRestoreModel: Bool {
        scenePhase == .active && !summaryQueue.pending.isEmpty && !model.isGenerating && model.state == .idle
    }

    private func startSummaries() {
        if scenePhase == .active { summaryQueue.start() }
    }
}

private struct AppTabBar: View {
    @Binding var selection: AppTab
    @Binding var showScan: Bool

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(AppTab.allCases, id: \.self) { tab in
                    Button { selection = tab } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tab.icon).font(.system(size: 18, weight: .medium))
                            Text(tab.rawValue).font(.system(size: 10, weight: selection == tab ? .bold : .medium))
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(selection == tab ? AppStyle.blue : AppStyle.secondary)
                        .frame(maxWidth: .infinity).frame(height: 58)
                        .background(selection == tab ? AppStyle.paleBlue : .clear, in: Capsule())
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selection == tab ? [.isSelected] : [])
                }
            }
            .padding(5)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(AppStyle.tabBarStroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.07), radius: 14, y: 5)

            Button { showScan = true } label: {
                Image(systemName: "viewfinder").font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 66, height: 66)
                    .background(AppStyle.solidBlue, in: Circle())
                    .shadow(color: AppStyle.solidBlue.opacity(0.25), radius: 12, y: 6)
            }
            .accessibilityLabel("Сканировать конспект")
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 4)
    }
}
