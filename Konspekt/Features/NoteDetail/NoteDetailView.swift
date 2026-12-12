import SwiftUI

struct NoteDetailView: View {
    let noteID: UUID
    @ObservedObject var repository: NotesRepository
    @ObservedObject var model: LocalModelSession
    @ObservedObject var summaryQueue: SummaryQueue
    @Binding var showModels: Bool
    @StateObject private var viewModel = NoteDetailViewModel()
    #if DEBUG
    @State private var clicks: CLIClickObserver?
    #endif
    @State private var saveFailed = false
    @State private var confirmDiscard = false
    @State private var openedPhoto: OpenedPhoto?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let note = repository.note(id: noteID) { content(note) }
            else { ContentUnavailableView("Конспект не найден", systemImage: "doc.questionmark") }
        }
        .background(AppStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $openedPhoto) { photo in
            PagePhotoViewer(image: photo.image, page: photo.page)
        }
        .onAppear {
            if let note = repository.note(id: noteID), !note.needsSummary, note.summary.isEmpty, note.formulas.isEmpty, !note.originals.isEmpty {
                viewModel.section = .text
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--preview-only") {
                clicks = CLIClickObserver(controls: ["note.text", "note.original", "note.structure", "note.edit", "note.cancel", "note.back"]) { command in
                    switch command {
                    case "note.edit":
                        if let note = repository.note(id: noteID) { edit(note) }
                    case "note.cancel": viewModel.showEdit = false
                    case "note.back": dismiss()
                    case "note.text": viewModel.section = .text
                    case "note.original": viewModel.section = .original
                    default: viewModel.section = .structure
                    }
                }
            }
            #endif
            #if DEBUG && targetEnvironment(simulator)
            if DebugOCR.shouldOpenOriginal(),
               let note = repository.note(id: noteID) {
                viewModel.section = .original
                openPhoto(note)
            }
            #endif
        }
        #if DEBUG
        .onDisappear { clicks = nil }
        #endif
    }

    private func edit(_ note: Note) {
        viewModel.draftTitle = note.title
        viewModel.draftText = note.rawText
        viewModel.showEdit = true
    }

    private func content(_ note: Note) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                HStack {
                    CircleIconButton(symbol: "chevron.left", label: "Назад") { dismiss() }
                    Spacer()
                    CircleIconButton(symbol: "pencil", label: "Изменить конспект") { edit(note) }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(note.subject) · \(note.pageCount) стр. · \(note.updatedLabel)")
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(AppStyle.blue)
                    Text(note.title).font(AppStyle.heading(34)).minimumScaleFactor(0.78).foregroundStyle(AppStyle.ink)
                }
                Picker("Раздел конспекта", selection: $viewModel.section) {
                    ForEach(note.originals.isEmpty ? NoteDetailViewModel.Section.allCases : [.structure, .text, .original], id: \.self) {
                        section in Text(section.rawValue).tag(section)
                    }
                }.pickerStyle(.segmented)

                if note.needsSummary {
                    summaryStatus(for: note)
                }

                switch viewModel.section {
                case .structure: structure(note)
                case .text: textSection(note)
                case .original: originalSection(note)
                }
            }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 26)
        }
        .sheet(isPresented: $viewModel.showEdit) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Название").font(.subheadline.bold())
                    TextField("Название конспекта", text: $viewModel.draftTitle)
                        .textFieldStyle(.roundedBorder)
                    Text("Текст").font(.subheadline.bold())
                    TextEditor(text: $viewModel.draftText)
                }
                .padding()
                .navigationTitle("Правка")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Отмена") {
                            if viewModel.hasChanges(to: note) { confirmDiscard = true }
                            else { viewModel.showEdit = false }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Сохранить") {
                            do {
                                try repository.updateText(viewModel.draftText, for: note.id, title: viewModel.draftTitle)
                                if note.rawText != viewModel.draftText { summaryQueue.clearError(for: note.id) }
                                viewModel.showEdit = false
                            } catch {
                                saveFailed = true
                            }
                        }
                        .disabled(!viewModel.hasChanges(to: note) ||
                                  viewModel.draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .interactiveDismissDisabled(viewModel.hasChanges(to: note))
                .confirmationDialog("Отменить правки?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                    Button("Отменить правки", role: .destructive) { viewModel.showEdit = false }
                    Button("Продолжить", role: .cancel) {}
                }
                .alert("Не удалось сохранить конспект", isPresented: $saveFailed) {
                    Button("Закрыть", role: .cancel) {}
                }
            }
        }
    }

    private func summaryStatus(for note: Note) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let active = summaryQueue.activeSummary, active.noteID == note.id {
                if active.total > 1 {
                    ProgressView("Готовим часть \(active.part) из \(active.total)…")
                } else {
                    ProgressView("Готовим конспект…")
                }
                HStack {
                    Text("Прошло")
                    Text(active.startedAt, style: .timer).monospacedDigit()
                }
                .font(.footnote)
                .foregroundStyle(AppStyle.secondary)
                if !active.text.isEmpty {
                    Text(active.text).textSelection(.enabled)
                }
            } else if let error = summaryQueue.summaryErrors[note.id] {
                Text("Не удалось составить конспект").font(.headline)
                Text(error).font(.footnote)
                Button("Повторить") { summaryQueue.clearError(for: note.id) }
            } else if case .ready = model.state {
                let waiting = summaryQueue.pending.filter { $0.id != summaryQueue.activeSummary?.noteID }
                if let index = waiting.firstIndex(where: { $0.id == note.id }) {
                    Text("В очереди · \(index + 1) из \(waiting.count)")
                }
            } else if model.isRestoring {
                ProgressView("Подготовка модели…")
            } else if case let .loading(_, progress) = model.state {
                ProgressView(value: progress) { Text("Загрузка модели…") }
            } else if case let .failed(message) = model.state {
                Text(message).font(.footnote)
                Button("Выбрать модель") { showModels = true }
            } else {
                Text("Фото и текст сохранены. Выберите модель, чтобы составить конспект на устройстве.")
                Button("Открыть модели") { showModels = true }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).surface()
    }

    private func structure(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            let points = note.summary.first == note.title && note.summary.count > 1 ? Array(note.summary.dropFirst()) : note.summary
            let check = !note.originals.isEmpty && ScanText.fragmented(note.rawText)
            if check {
                Label("Много коротких строк. Сверьте текст с оригиналом.", systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(AppStyle.secondary)
            }
            if !points.isEmpty {
                Text(check ? "Черновик" : "Кратко").font(AppStyle.heading(22))
                VStack(alignment: .leading, spacing: 13) {
                    ForEach(Array(points.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .top, spacing: 10) {
                            if points.count > 1 && ScanText.kind(item) != .heading { Text("•").foregroundStyle(AppStyle.blue).fontWeight(.bold) }
                            Text(verbatim: item).font(ScanText.kind(item) == .heading ? .headline : .system(size: 15)).foregroundStyle(AppStyle.ink)
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading).surface()
            } else if !note.needsSummary && note.formulas.isEmpty {
                Text("Добавьте текст, чтобы составить конспект.").foregroundStyle(AppStyle.secondary)
            }
            if !note.formulas.isEmpty {
                Text("Формулы").font(AppStyle.heading(22)).padding(.top, 3)
                VStack(spacing: 0) {
                    ForEach(Array(note.formulas.enumerated()), id: \.element.id) { index, formula in
                        if index > 0 { Divider() }
                        Button { viewModel.showOriginal(page: formula.page) } label: {
                            HStack(alignment: .center, spacing: 8) {
                                Text(verbatim: formula.text).font(.system(size: 16, weight: .semibold, design: .serif)).italic().foregroundStyle(AppStyle.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if formula.page > 0 {
                                    Text("стр. \(formula.page)").font(.system(size: 11, weight: .bold)).foregroundStyle(AppStyle.secondary)
                                    .padding(.horizontal, 8).padding(.vertical, 5).background(AppStyle.pale, in: Capsule())
                                }
                            }.padding(.vertical, 13)
                        }.buttonStyle(.plain).disabled(formula.page == 0)
                    }
                }.padding(.horizontal, 17).surface()
            }
        }
    }

    private func textSection(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Распознанный текст").font(AppStyle.heading(22))
            Text(note.rawText.isEmpty ? "Текст не найден. Его можно добавить вручную." : note.rawText)
                .font(.body).lineSpacing(5).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(18).surface()
            if !note.originals.isEmpty {
                Button {
                    viewModel.section = .original
                    openPhoto(note)
                } label: {
                    Label("Открыть оригинал", systemImage: "photo")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func originalSection(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Страница \(viewModel.selectedPage)").font(AppStyle.heading(22))
                Spacer()
                if note.pageCount > 1 {
                    Button { viewModel.selectedPage -= 1 } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }.disabled(viewModel.selectedPage <= 1).accessibilityLabel("Предыдущая страница")
                    Text("\(viewModel.selectedPage) / \(note.pageCount)").font(.subheadline).foregroundStyle(AppStyle.secondary)
                    Button { viewModel.selectedPage += 1 } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    }.disabled(viewModel.selectedPage >= note.pageCount).accessibilityLabel("Следующая страница")
                }
            }
            if let url = note.originals.dropFirst(viewModel.selectedPage - 1).first,
               let image = UIImage(contentsOfFile: url.path) {
                Button {
                    openedPhoto = OpenedPhoto(image: image, page: viewModel.selectedPage)
                } label: {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(10)
                                .background(.black.opacity(0.7), in: Circle())
                                .padding(8)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Открыть фото страницы \(viewModel.selectedPage)")
            } else if !note.originals.isEmpty {
                ContentUnavailableView("Фото недоступно", systemImage: "photo")
            } else {
                VStack(spacing: 20) {
                    NoteThumbnail().frame(height: 160).padding(.horizontal, 20)
                    Text("Пример оригинала").font(.headline)
                    Text("Здесь будет снимок страницы").font(.subheadline)
                        .foregroundStyle(AppStyle.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity).padding(.vertical, 28).padding(.horizontal, 15).surface()
            }
        }
    }

    private func openPhoto(_ note: Note) {
        let index = viewModel.selectedPage - 1
        guard note.originals.indices.contains(index),
              let image = UIImage(contentsOfFile: note.originals[index].path) else { return }
        openedPhoto = OpenedPhoto(image: image, page: viewModel.selectedPage)
    }

    private struct OpenedPhoto: Identifiable {
        let image: UIImage
        let page: Int
        var id: Int { page }
    }
}
