import SwiftUI

struct LibraryView: View {
    @ObservedObject var repository: NotesRepository
    @ObservedObject var model: LocalModelSession
    let openNote: (UUID) -> Void
    @State private var demoPhoto: Note?
    @StateObject private var viewModel = LibraryViewModel()
    private let columns = [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                search
                subjects
                let notes = viewModel.filteredNotes(repository.notes)
                HStack(alignment: .firstTextBaseline) {
                    Text(viewModel.query.isEmpty ? (viewModel.newestFirst ? "Недавние" : "Сначала старые") : "Результаты").font(AppStyle.heading(23)).foregroundStyle(AppStyle.ink)
                    Spacer()
                    Text(noteCountLabel(notes.count))
                        .font(.subheadline).foregroundStyle(AppStyle.secondary)
                }
                if notes.isEmpty {
                    if repository.notes.isEmpty {
                        ContentUnavailableView("Пока нет конспектов", systemImage: "books.vertical",
                                               description: Text("Добавьте фото страниц кнопкой сканирования."))
                    } else {
                        ContentUnavailableView("Ничего не найдено", systemImage: "magnifyingglass")
                    }
                } else {
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(notes) { note in
                            if isDemoSource(note) {
                                Button { demoPhoto = note } label: {
                                    NoteCard(note: note)
                                        .overlay(alignment: .topLeading) {
                                            Text("Создать").font(.caption.bold()).foregroundStyle(.white)
                                                .padding(.horizontal, 10).padding(.vertical, 5)
                                                .background(AppStyle.solidBlue, in: Capsule()).padding(8)
                                        }
                                }.buttonStyle(.plain)
                            } else {
                                noteLink(note)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 20)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: repository.subjects) { _, subjects in
            if let selected = viewModel.selectedSubject, !subjects.contains(selected) {
                viewModel.selectedSubject = nil
            }
        }
        .sheet(item: $demoPhoto) { photo in
            ScanView(model: model, source: photo, subjects: repository.subjects) { pages, title, subject in
                let saved = try repository.addScan(pages, title: title, subject: subject)
                demoPhoto = nil
                openNote(saved.id)
            }
        }
        #if DEBUG
        .task {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--demo-library") { viewModel.selectedSubject = "Демо" }
            if let sample = DebugOCR.DemoPhoto.allCases.first(where: { args.contains("--open-" + $0.id.uuidString) }) {
                demoPhoto = repository.note(id: sample.id)
            }
        }
        #endif
        .confirmationDialog("Порядок конспектов", isPresented: $viewModel.showFilters) {
            Button("Сначала новые") { viewModel.newestFirst = true }
            Button("Сначала старые") { viewModel.newestFirst = false }
        }
    }

    private func isDemoSource(_ note: Note) -> Bool {
        #if DEBUG
        if DebugOCR.DemoPhoto.allCases.contains(where: { $0.id == note.id }) { return true }
        #endif
        return DemoLibrary.isSource(note.id)
    }

    private func noteLink(_ note: Note) -> some View {
        NavigationLink(value: note.id) { NoteCard(note: note) }.buttonStyle(.plain)
    }

    private func noteCountLabel(_ count: Int) -> String {
        let lastTwo = count % 100
        let last = count % 10
        let noun: String
        if (11...14).contains(lastTwo) { noun = "конспектов" }
        else if last == 1 { noun = "конспект" }
        else if (2...4).contains(last) { noun = "конспекта" }
        else { noun = "конспектов" }
        return "\(count) \(noun)"
    }

    private var header: some View {
        HStack {
            Text("Конспекты").font(AppStyle.heading(34)).foregroundStyle(AppStyle.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            CircleIconButton(symbol: "line.3.horizontal.decrease", label: "Порядок конспектов") { viewModel.showFilters = true }
        }
    }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(AppStyle.secondary)
            TextField("Поиск по тексту и формулам", text: $viewModel.query)
                .font(.system(size: 16)).submitLabel(.search).accessibilityLabel("Поиск по конспектам")
            if !viewModel.query.isEmpty {
                Button { viewModel.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(AppStyle.secondary) }
                    .accessibilityLabel("Очистить поиск")
            }
        }.padding(.horizontal, 18).frame(height: 49).background(AppStyle.pale, in: Capsule())
    }

    private var subjects: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                subjectChip("Все", isSelected: viewModel.selectedSubject == nil) { viewModel.selectedSubject = nil }
                ForEach(viewModel.subjects(in: repository.notes), id: \.self) { subject in
                    subjectChip(subject, isSelected: viewModel.selectedSubject == subject) { viewModel.selectedSubject = subject }
                }
            }
        }
    }

    private func subjectChip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isSelected ? AppStyle.selectionText : AppStyle.ink)
                .padding(.horizontal, 18).frame(height: 44)
                .background(isSelected ? AppStyle.selectionFill : AppStyle.surface, in: Capsule())
                .overlay(Capsule().stroke(isSelected ? .clear : AppStyle.border))
        }.accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

private struct NoteCard: View {
    let note: Note
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let url = note.originals.first {
                Color.clear.frame(height: 108)
                    .overlay { PageThumbnail(id: note.id, url: url, fill: true) }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .surface(16)
                    .accessibilityHidden(true)
            } else {
                NoteThumbnail().frame(height: 108)
            }
            Text(note.title).font(.system(size: 16, weight: .bold)).foregroundStyle(AppStyle.ink).lineLimit(2)
            Text("\(note.subject) · \(note.pageCount) стр. · \(note.updatedLabel)")
                .font(.system(size: 12)).foregroundStyle(AppStyle.secondary).lineLimit(2)
        }.frame(maxWidth: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
    }
}

struct NoteThumbnail: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            line(0.64, AppStyle.ink.opacity(0.85))
            line(0.92, AppStyle.skeleton)
            line(0.80, AppStyle.yellow)
            line(0.86, AppStyle.skeleton)
            line(0.56, AppStyle.skeleton)
            line(0.72, AppStyle.skeleton)
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).surface(16)
            .accessibilityHidden(true)
    }
    private func line(_ factor: CGFloat, _ color: Color) -> some View {
        GeometryReader { proxy in Capsule().fill(color).frame(width: proxy.size.width * factor, height: 4) }.frame(height: 4)
    }
}

struct SubjectField: View {
    @Binding var selection: String
    let subjects: [String]

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(AppStyle.blue)
            TextField("Предмет", text: $selection)
                .textInputAutocapitalization(.sentences).submitLabel(.done).accessibilityLabel("Предмет")
            if !selection.isEmpty {
                Button { selection = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(AppStyle.secondary).accessibilityLabel("Очистить предмет")
            }
            if !subjects.isEmpty {
                Menu {
                    ForEach(subjects, id: \.self) { subject in
                        Button(subject) { selection = subject }
                    }
                } label: {
                    Image(systemName: "chevron.down").frame(width: 44, height: 44)
                }.accessibilityLabel("Выбрать предмет")
            }
        }
        .padding(.leading, 14).padding(.trailing, subjects.isEmpty ? 14 : 4)
        .frame(minHeight: 48).surface(14)
    }
}
