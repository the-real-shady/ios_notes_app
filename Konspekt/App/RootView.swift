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
    @StateObject private var repository = MockNotesRepository()
    @State private var selection: AppTab = .library
    @State private var showScan = false
    @State private var path: [UUID] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch selection {
                case .library: LibraryView(repository: repository)
                case .study: StudyView(repository: repository)
                case .settings: SettingsView()
                }
            }
            .background(AppStyle.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                AppTabBar(selection: $selection, showScan: $showScan)
            }
            .navigationDestination(for: UUID.self) { id in
                NoteDetailView(noteID: id, repository: repository)
            }
        }
        .sheet(isPresented: $showScan) {
            ScanView { pageCount in
                let note = repository.addDemoScan(pageCount: pageCount)
                selection = .library
                showScan = false
                path.append(note.id)
            }
        }
        .tint(AppStyle.blue)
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
            .overlay(Capsule().stroke(.white.opacity(0.9), lineWidth: 1))
            .shadow(color: .black.opacity(0.07), radius: 14, y: 5)

            Button { showScan = true } label: {
                Image(systemName: "viewfinder").font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 66, height: 66)
                    .background(AppStyle.blue, in: Circle())
                    .shadow(color: AppStyle.blue.opacity(0.25), radius: 12, y: 6)
            }
            .accessibilityLabel("Сканировать конспект")
        }
        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 4)
    }
}
