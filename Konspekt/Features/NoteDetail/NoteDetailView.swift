import SwiftUI

struct NoteDetailView: View {
    let noteID: UUID
    @ObservedObject var repository: NotesRepository
    @ObservedObject var study: StudyRepository
    @State private var newDeck: StudyDeckRoute?
    @State private var deckError = false
    @ObservedObject var model: LocalModelSession
    @ObservedObject var summaryQueue: SummaryQueue
    @Binding var showModels: Bool
    @StateObject private var viewModel = NoteDetailViewModel()
    #if DEBUG
    @State private var clicks: CLIClickObserver?
    #endif
    @AppStorage("cloudScan") private var cloudScan = false
    @State private var confirmDelete = false
    @State private var confirmRefresh = false
    @State private var refresh: Task<Void, Never>?
    @State private var failure: String?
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
        .onDisappear { refresh?.cancel() }
        .alert("Не удалось выполнить действие", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button("Закрыть", role: .cancel) {}
        } message: { Text(failure ?? "") }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $newDeck) { route in
            DeckDetailView(deckID: route.deckID, repository: study)
        }
        .alert("Не удалось создать карточки", isPresented: $deckError) {
            Button("Закрыть", role: .cancel) {}
        }
        .fullScreenCover(item: $openedPhoto) { photo in
            PagePhotoViewer(image: photo.image, page: photo.page)
        }
        .onAppear {
            if let note = repository.note(id: noteID), !note.needsSummary, note.reviewPages.isEmpty, note.summary.isEmpty, note.formulas.isEmpty, !note.originals.isEmpty {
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
        viewModel.draftSubject = note.subject
        viewModel.draftTitle = note.title
        viewModel.draftText = note.rawText
        viewModel.showEdit = true
    }

    private enum Anchor { case formulas }

    private func content(_ note: Note) -> some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                HStack {
                    CircleIconButton(symbol: "chevron.left", label: "Назад") { dismiss() }
                    Spacer()
                    if viewModel.section == .structure && !note.formulas.isEmpty {
                        Button("Формулы", systemImage: "function") {
                            withAnimation { proxy.scrollTo(Anchor.formulas, anchor: .top) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .padding(.horizontal, 8)
                    }
                    Menu {
                        Button("Изменить", systemImage: "pencil") { edit(note) }
                        if note.cloudGenerated {
                            Button("Обновить по тексту", systemImage: "arrow.clockwise") { confirmRefresh = true }
                                .disabled(!canRefresh(note))
                        }
                        Button("Удалить конспект", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                            .background(AppStyle.surface, in: Circle()).overlay(Circle().stroke(AppStyle.border))
                    }
                    .accessibilityLabel("Действия с конспектом")
                    .disabled(refresh != nil)
                    .confirmationDialog("Удалить конспект?", isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Удалить конспект", role: .destructive) {
                            do {
                                try repository.delete(note.id)
                                summaryQueue.clearError(for: note.id)
                                dismiss()
                            } catch { failure = error.localizedDescription }
                        }
                    } message: { Text("Текст и фотографии будут удалены. Созданные карточки останутся в разделе «Учить».") }
                    .confirmationDialog("Обновить конспект?", isPresented: $confirmRefresh, titleVisibility: .visible) {
                        Button("Обновить по тексту") { regenerate(note) }
                    } message: {
                        Text("В облако отправится текущий текст без фотографий. Обновятся тезисы, формулы и карточки. Прогресс сохранится у совпавших карточек.")
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 6)
                ScrollView {
                    VStack(alignment: .leading, spacing: 17) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("\(note.subject) · \(note.pageCount) стр. · \(note.updatedLabel)")
                                .font(.system(size: 13, weight: .bold)).foregroundStyle(AppStyle.blue)
                            Text(note.title).font(AppStyle.heading(34)).minimumScaleFactor(0.78).foregroundStyle(AppStyle.ink)
                        }
                        Picker("Раздел конспекта", selection: $viewModel.section) {
                            ForEach(note.originals.isEmpty ? [.structure, .text] : NoteDetailViewModel.Section.allCases, id: \.self) {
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
                    }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 26)
                }
                .id(viewModel.section)
            }
        }
        .sheet(isPresented: $viewModel.showEdit) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Название").font(.subheadline.bold())
                    TextField("Название конспекта", text: $viewModel.draftTitle)
                        .textFieldStyle(.roundedBorder)
                    SubjectField(selection: $viewModel.draftSubject, subjects: repository.subjects)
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
                                try repository.updateText(viewModel.draftText, for: note.id, title: viewModel.draftTitle,
                                                          subject: viewModel.draftSubject)
                                if let saved = repository.note(id: note.id) { try study.sync(saved) }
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

    private func canRefresh(_ note: Note) -> Bool {
        cloudScan && !note.rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func regenerate(_ note: Note) {
        guard refresh == nil, canRefresh(note) else { return }
        refresh = Task {
            defer { refresh = nil }
            do {
                try await repository.regenerate(note.id)
                if let updated = repository.note(id: note.id) {
                    try study.sync(updated, replaceCards: true)
                    viewModel.section = .structure
                }
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }

    private func structure(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if refresh != nil {
                HStack {
                    ProgressView("Обновляем конспект")
                    Spacer()
                    Button("Отменить") { refresh?.cancel() }
                }
            } else if note.sourceChanged {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Текст изменён. Здесь показана предыдущая версия.", systemImage: "clock")
                        .font(.subheadline).foregroundStyle(AppStyle.secondary)
                    if note.cloudGenerated {
                        if canRefresh(note) {
                            Button("Обновить по тексту", systemImage: "arrow.clockwise") { confirmRefresh = true }
                        } else {
                            Text(cloudScan ? "Добавьте текст для обновления." : "Включите облачную обработку в настройках.")
                                .font(.footnote)
                        }
                    }
                }.padding(16).surface()
            }
            if !note.reviewPages.isEmpty {
                Text("Без тезисов").font(.headline)
                ForEach(note.reviewPages, id: \.self) { page in
                    Button("Проверить страницу \(page)", systemImage: "doc.viewfinder") {
                        viewModel.showOriginal(page: page)
                    }
                }
            }
            if let deck = study.decks.first(where: { $0.noteID == note.id }) {
                NavigationLink(value: StudyDeckRoute(deckID: deck.id)) {
                    HStack {
                        Label("Карточки", systemImage: "rectangle.stack")
                        Spacer()
                        Text("\(deck.cards.count)").monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(AppStyle.blue)
                    .padding(.horizontal, 16).frame(minHeight: 48)
                    .background(AppStyle.paleBlue, in: RoundedRectangle(cornerRadius: 16))
                }
            } else if !note.sourceChanged && !note.needsSummary && !StudyRepository.cards(for: note).isEmpty {
                Button("Создать карточки", systemImage: "rectangle.stack.badge.plus") {
                    do { newDeck = StudyDeckRoute(deckID: try study.createDeck(for: note).id) }
                    catch { deckError = true }
                }
            }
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
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            if points.count > 1 && ScanText.kind(item) != .heading { Text("•").foregroundStyle(AppStyle.blue).fontWeight(.bold) }
                            MathText(source: item, size: 16).font(ScanText.kind(item) == .heading ? .headline : .system(size: 15)).foregroundStyle(AppStyle.ink)
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading).surface()
            } else if !note.needsSummary && note.formulas.isEmpty && note.reviewPages.isEmpty {
                Text("Добавьте текст, чтобы составить конспект.").foregroundStyle(AppStyle.secondary)
            }
            if !note.formulas.isEmpty {
                Text("Формулы").font(AppStyle.heading(22)).padding(.top, 8).id(Anchor.formulas)
                VStack(spacing: 0) {
                    ForEach(Array(note.formulas.enumerated()), id: \.element.id) { index, formula in
                        if index > 0 { Divider() }
                        Button {
                            viewModel.selectedPage = formula.page
                            openPhoto(note)
                        } label: {
                            HStack(alignment: .center, spacing: 8) {
                                VStack(alignment: .leading, spacing: 6) {
                                    MathText(source: formula.text, size: 18, display: true)
                                        .font(.system(size: 15)).foregroundStyle(AppStyle.ink)
                                    if SeriesCheck.mismatchedIndex(formula.text) {
                                        Label("Проверьте границы суммы. Справа остался индекс суммирования.",
                                              systemImage: "exclamationmark.triangle")
                                            .font(.caption).foregroundStyle(AppStyle.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                if formula.page > 0 {
                                    Text("стр. \(formula.page)").font(.system(size: 11, weight: .bold)).foregroundStyle(AppStyle.secondary)
                                    .padding(.horizontal, 8).padding(.vertical, 5).background(AppStyle.pale, in: Capsule())
                                }
                            }.padding(.vertical, 13)
                        }.buttonStyle(.plain).disabled(formula.page == 0 || note.originals.isEmpty)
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
            } else {
                ContentUnavailableView("Фото недоступно", systemImage: "photo")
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
