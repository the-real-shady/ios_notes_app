import PhotosUI
import SwiftUI
import VisionKit

struct ScanView: View {
    @ObservedObject var model: LocalModelSession
    var source: Note? = nil
    var subjects: [String] = []
    var onSave: ([ScannedPage], String, String) throws -> Void
    @StateObject private var viewModel = ScanViewModel()
    @State private var photos: [PhotosPickerItem] = []
    @State private var preview: ScannedPage?
    #if DEBUG
    @State private var clicks: CLIClickObserver?
    #endif
    @State private var editing: ScannedPage?
    @State private var importTask: Task<Void, Never>?
    @State private var showPicker = false
    @State private var showCamera = false
    @AppStorage("cloudScan") private var cloudScan = false
    @State private var confirmClose = false
    @Environment(\.dismiss) private var dismiss

    private var draftFolder: URL {
        let root = URL.applicationSupportDirectory.appendingPathComponent("ScanDrafts", isDirectory: true)
        if let source { return root.appendingPathComponent(source.id.uuidString) }
        return root.appendingPathComponent("new")
    }

    private var scanTitle: String {
        if let source { return source.title }
        return "Новый конспект"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(scanTitle).font(AppStyle.heading(28)).accessibilityAddTraits(.isHeader)
                    if !viewModel.pages.isEmpty && !viewModel.draftUnavailable {
                        SubjectField(selection: $viewModel.subject, subjects: subjects)
                            .disabled(viewModel.isImporting)
                    }
                    if viewModel.draftUnavailable {
                        Button("Удалить повреждённый черновик", role: .destructive) { confirmClose = true }
                    } else if viewModel.pages.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "doc.viewfinder")
                                .font(.system(size: 36)).foregroundStyle(AppStyle.blue)
                            Text("Добавьте страницы").font(.headline)
                            Text("Выбирайте фото в порядке страниц.")
                                .font(.subheadline).foregroundStyle(AppStyle.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(28).surface()
                        sourceButtons
                        #if DEBUG
                        examples
                        #endif
                    } else if viewModel.pendingCount == viewModel.pages.count {
                        pageGrid
                    } else {
                        if viewModel.pendingCount == 0 {
                            titleField
                            if viewModel.needsReview {
                                Label("Сверьте текст и формулы с фото", systemImage: "exclamationmark.triangle")
                                    .font(.subheadline).foregroundStyle(AppStyle.secondary)
                            }
                        }
                        ForEach(Array(viewModel.pages.enumerated()), id: \.element.id) { index, page in
                            pageRow(page, number: index + 1)
                        }
                    }
                }
                .foregroundStyle(AppStyle.ink)
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(AppStyle.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") {
                        if viewModel.pages.isEmpty { dismiss() } else { confirmClose = true }
                    }
                }
                if !viewModel.pages.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            #if !targetEnvironment(simulator)
                            if VNDocumentCameraViewController.isSupported {
                                Button("Снять камерой", systemImage: "camera") { showCamera = true }
                            }
                            #endif
                            Button("Выбрать фото", systemImage: "photo.on.rectangle") { showPicker = true }
                        } label: { Label("Добавить страницу", systemImage: "plus") }
                        .disabled(viewModel.isImporting)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if let progress = viewModel.progress {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(viewModel.recognizing ? (cloudScan ? "Создаём конспект" : "Распознаём текст") : "Добавляем фото")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("Остановить") { importTask?.cancel() }.font(.subheadline)
                                .frame(minHeight: 44)
                        }
                        ProgressView(value: Double(cloudScan && viewModel.recognizing ? viewModel.completedCount : progress.current - 1), total: Double(progress.total))
                            .tint(AppStyle.blue)
                        Text("Страница \(progress.current) из \(progress.total)")
                            .monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        if let error = viewModel.error {
                            Text(error).foregroundStyle(AppStyle.solidCoral)
                        }
                        if !viewModel.pages.isEmpty {
                            Button { primaryAction() } label: {
                                Text(actionTitle).font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                            }
                            .buttonStyle(.borderedProminent).tint(AppStyle.solidBlue)
                        }
                    }
                }
                .font(.footnote)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(.regularMaterial)
            }
        }
        .interactiveDismissDisabled(!viewModel.pages.isEmpty)
        .confirmationDialog(viewModel.draftUnavailable ? "Удалить черновик?" : "Закрыть конспект?", isPresented: $confirmClose, titleVisibility: .visible) {
            if !viewModel.draftUnavailable && cloudScan && viewModel.pendingCount > 0 {
                Button("Сохранить черновик") { closeScan(keep: true) }
            }
            Button("Удалить черновик", role: .destructive) { closeScan(keep: false) }
            Button("Отмена", role: .cancel) {}
        }
        .onDisappear {
            importTask?.cancel()
            #if DEBUG
            if !showCamera && preview == nil { clicks = nil }
            #endif
        }
        .fullScreenCover(item: $preview) { page in
            if let image = UIImage(data: page.image) {
                PagePhotoViewer(image: image, page: (viewModel.pages.firstIndex { $0.id == page.id } ?? 0) + 1)
            }
        }
        .sheet(item: $editing) { page in
            PageEditor(page: page, initialText: page.text, number: (viewModel.pages.firstIndex { $0.id == page.id } ?? 0) + 1, model: model, save: viewModel.update)
        }
        .photosPicker(isPresented: $showPicker, selection: $photos, maxSelectionCount: 20,
                      selectionBehavior: .ordered, matching: .images)
        .onChange(of: photos) { _, selected in
            guard !selected.isEmpty else { return }
            importTask = Task {
                await viewModel.addPages(count: selected.count) { index in
                    guard let data = try await selected[index].loadTransferable(type: Data.self) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    return data
                }
                photos = []
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            DocumentCamera { result in
                showCamera = false
                switch result {
                case let .success(scan):
                    guard let scan else { return }
                    importTask = Task {
                        await viewModel.addPages(count: scan.pageCount) { index in
                            guard let data = scan.imageOfPage(at: index).jpegData(compressionQuality: 0.9) else {
                                throw CocoaError(.fileReadCorruptFile)
                            }
                            return data
                        }
                    }
                case let .failure(error): viewModel.error = error.localizedDescription
                }
            }
            .ignoresSafeArea()
        }
        .task {
            viewModel.openDraft(in: draftFolder)
            guard !viewModel.draftUnavailable else { return }
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if args.contains("controls") || args.contains("--preview-only") {
                clicks = CLIClickObserver(controls: ["scan.example", "scan.recognize", "scan.save", "scan.review", "scan.photo"]) { control in
                    guard !viewModel.isImporting, editing == nil, preview == nil else { return }
                    switch control {
                    case "scan.review" where viewModel.pendingCount == 0: editing = viewModel.pages.first
                    case "scan.photo": preview = viewModel.pages.first
                    case "scan.example" where viewModel.pages.isEmpty: loadExample(.lecture)
                    case "scan.recognize" where viewModel.pendingCount > 0: primaryAction()
                    case "scan.save" where viewModel.pendingCount == 0: save()
                    default: break
                    }
                }
            }
            #endif
            if let source {
                if viewModel.pages.isEmpty {
                    viewModel.subject = source.subject
                    await viewModel.addPages(count: source.originals.count) { try Data(contentsOf: source.originals[$0]) }
                }
                return
            }
            #if DEBUG
            await DebugOCR.runSample(into: viewModel, save: save)
            if ProcessInfo.processInfo.arguments.contains("--review-block") { editing = viewModel.pages.first }
            #endif
        }
    }

    private func closeScan(keep: Bool) {
        let running = importTask
        running?.cancel()
        Task {
            await running?.value
            do {
                if keep { try viewModel.saveDraft() }
                else { try viewModel.clearDraft() }
                dismiss()
            } catch {
                viewModel.error = "Не удалось изменить черновик. Проверьте свободное место."
            }
        }
    }

    private var pageGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Страницы").font(.headline)
                Text("\(viewModel.pages.count)").foregroundStyle(AppStyle.secondary)
                Spacer()
                if viewModel.completedCount > 0 {
                    Text("Готово \(viewModel.completedCount) из \(viewModel.pages.count)")
                        .font(.subheadline).foregroundStyle(AppStyle.green)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 12)], spacing: 14) {
                ForEach(Array(viewModel.pages.enumerated()), id: \.element.id) { index, page in
                    let active = viewModel.recognizing && viewModel.progress?.current == index + 1
                    VStack(spacing: 0) {
                        Button { preview = page } label: {
                            Color.white.aspectRatio(0.75, contentMode: .fit)
                                .overlay {
                                    PageThumbnail(id: page.id, data: page.image)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Увеличить страницу \(index + 1)")
                        HStack(spacing: 0) {
                            Text("\(index + 1)").font(.subheadline.weight(.medium)).padding(.leading, 12)
                            Spacer(minLength: 0)
                            if viewModel.isComplete(page) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(AppStyle.green)
                                    .accessibilityLabel("Готово")
                            }
                            if active {
                                ProgressView().controlSize(.small).frame(width: 44, height: 44)
                            } else {
                                pageMenu(page, number: index + 1)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .surface(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AppStyle.blue, lineWidth: active ? 2 : 0))
                }
            }
            .disabled(viewModel.isImporting)
        }
    }

    private var titleField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Название").font(.subheadline.weight(.semibold))
            TextField(viewModel.suggestedTitle, text: $viewModel.title)
                .submitLabel(.done).padding(14).surface()
        }
    }

    private var actionTitle: String {
        if cloudScan && viewModel.pendingCount > 0 {
            if viewModel.completedCount == viewModel.pages.count { return "Сохранить конспект" }
            if viewModel.completedCount > 0 { return "Продолжить" }
            return viewModel.error == nil ? "Создать конспект" : "Повторить"
        }
        if viewModel.pendingCount > 0 { return "Распознать текст" }
        return viewModel.pages.allSatisfy { $0.text.isEmpty } ? "Сохранить фото" : "Создать конспект"
    }

    private func processCloud() {
        importTask = Task {
            do {
                let pages = try await viewModel.cloudPages()
                try Task.checkCancellation()
                try onSave(pages, viewModel.title, viewModel.subject)
                try? viewModel.clearDraft()
            } catch {
                guard !Task.isCancelled else { return }
                if error is URLError {
                    viewModel.error = "Нет связи с сервисом. Проверьте подключение к интернету."
                } else if let failure = error as? RouterError {
                    viewModel.error = failure.localizedDescription
                } else {
                    viewModel.error = "Не удалось сохранить конспект. Проверьте свободное место."
                }
            }
        }
    }

    private func primaryAction() {
        guard !viewModel.isImporting else { return }
        if cloudScan && viewModel.pendingCount > 0 {
            processCloud()
        } else if viewModel.pendingCount > 0 {
            importTask = Task {
                #if DEBUG
                let start = ProcessInfo.processInfo.systemUptime
                #endif
                await viewModel.recognizePages()
                #if DEBUG
                print("VISION_RUN", ProcessInfo.processInfo.systemUptime - start, viewModel.pages.map { $0.blocks.count })
                fflush(stdout)
                #endif
            }
        } else {
            save()
        }
    }

    #if DEBUG
    private func loadExample(_ example: DebugOCR.Example) {
        importTask = Task { await example.load(into: viewModel) }
    }

    private var examples: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Примеры").font(AppStyle.heading(22))
            ForEach(DebugOCR.Example.allCases.filter(\.available), id: \.self) { example in
                Button { loadExample(example) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: example == .lecture ? "doc.on.doc" : "pencil.line")
                            .foregroundStyle(AppStyle.blue).frame(width: 26)
                        Text(example.rawValue).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(example.count) стр.").font(.footnote).foregroundStyle(AppStyle.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(AppStyle.secondary)
                    }.padding(16).surface()
                }.buttonStyle(.plain)
            }
        }
        .disabled(viewModel.isImporting)
    }
    #endif

    private func save() {
        guard !viewModel.pages.isEmpty, !viewModel.isImporting, viewModel.pendingCount == 0 else { return }
        do {
            try onSave(viewModel.pages, viewModel.title, viewModel.subject)
            try? viewModel.clearDraft()
        } catch {
            viewModel.error = "Не удалось сохранить конспект. Проверьте свободное место и попробуйте ещё раз."
        }
    }

    private var sourceButtons: some View {
        VStack(spacing: 10) {
            #if !targetEnvironment(simulator)
            if VNDocumentCameraViewController.isSupported {
                Button { showCamera = true } label: {
                    Label("Сканировать камерой", systemImage: "camera")
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .foregroundStyle(.white)
                }
                .buttonStyle(.borderedProminent)
                .tint(AppStyle.solidBlue)
            }
            #endif
            Button { showPicker = true } label: {
                Label("Выбрать фото", systemImage: "photo.on.rectangle")
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .tint(AppStyle.solidBlue)
        }
        .disabled(viewModel.isImporting)
    }

    private func pageMenu(_ page: ScannedPage, number: Int) -> some View {
        Menu {
            if !page.needsOCR {
                Button("Открыть фото", systemImage: "photo") { preview = page }
            }
            Button("Выше", systemImage: "arrow.up") { viewModel.move(number - 1, by: -1) }
                .disabled(number == 1)
            Button("Ниже", systemImage: "arrow.down") { viewModel.move(number - 1, by: 1) }
                .disabled(number == viewModel.pages.count)
            Button("Убрать", systemImage: "trash", role: .destructive) { viewModel.remove(page) }
        } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44)
        }.accessibilityLabel("Действия со страницей \(number)")
    }

    private func pageRow(_ page: ScannedPage, number: Int) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    if page.needsOCR { preview = page } else { editing = page }
                } label: {
                    HStack(spacing: 12) {
                        if !page.needsOCR {
                            PageThumbnail(id: page.id, data: page.image)
                                .frame(width: 56, height: 74).accessibilityHidden(true)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Страница \(number)").font(.headline)
                            if !page.needsOCR {
                                Text(page.text.isEmpty ? "Текст не найден. Добавить вручную" : page.text)
                                    .font(.subheadline).foregroundStyle(page.text.isEmpty ? AppStyle.blue : AppStyle.secondary)
                                    .lineLimit(3).multilineTextAlignment(.leading)
                            }
                        }
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                pageMenu(page, number: number)
            }
            if page.needsOCR {
                Button { preview = page } label: {
                    PageThumbnail(id: page.id, data: page.image)
                        .frame(maxWidth: .infinity, maxHeight: 155)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption.bold()).foregroundStyle(.white)
                                .padding(8).background(.black.opacity(0.6), in: Circle()).padding(4)
                        }
                }.accessibilityLabel("Увеличить страницу \(number)")
            }
        }
        .disabled(viewModel.isImporting)
        .padding(.horizontal, 14).padding(.bottom, 12).padding(.top, 5).surface()
    }
}

struct PageThumbnail: View {
    let id: UUID
    var data: Data?
    var url: URL?
    var fill = false
    @State private var thumbnail: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
                    .accessibilityLabel("Не удалось открыть фото")
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: id) {
            failed = false
            let image = await Task.detached(priority: .utility) { [data, url] in
                let source = data.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
                    ?? url.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
                return PhotoPreview.thumbnail(source)
            }.value
            guard !Task.isCancelled else { return }
            thumbnail = image
            failed = image == nil
        }
    }
}

private struct BlockMap: View {
    let image: CGImage
    let blocks: [ScanBlock]
    let selected: Int
    let open: (Int) -> Void

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable().scaledToFit()
            .overlay {
                GeometryReader { proxy in
                    ForEach(blocks.indices, id: \.self) { i in
                        let bounds = blocks[i].bounds
                        let color = i == selected ? AppStyle.solidBlue : Color.teal
                        Button { open(i) } label: {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(color.opacity(0.10))
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color, lineWidth: 1.5))
                                .overlay(alignment: .leading) {
                                    if bounds.height * proxy.size.height >= 23 {
                                        Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.white)
                                            .frame(width: 22, height: 22).background(color, in: Circle())
                                            .padding(.leading, 3)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Фрагмент \(i + 1)")
                        .frame(width: bounds.width * proxy.size.width, height: bounds.height * proxy.size.height)
                        .position(x: bounds.midX * proxy.size.width, y: (1 - bounds.midY) * proxy.size.height)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

private struct PageEditor: View {
    @State var page: ScannedPage
    let initialText: String
    @State private var confirmDiscard = false
    private var hasChanges: Bool { page.text != initialText || review?.changes.isEmpty == false }
    let number: Int
    #if DEBUG
    @State private var clicks: CLIClickObserver?
    #endif
    @State private var overview = true
    @State private var zoom = false
    @ObservedObject var model: LocalModelSession
    let save: (ScannedPage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var index = 0
    @State private var review: FragmentReview?
    @State private var selectedLine: Int?
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    @State private var stopping = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if page.blocks.count > 1 && overview {
                        Text("Выберите фрагмент для проверки").font(.subheadline)
                            .foregroundStyle(AppStyle.secondary)
                        if let image {
                            BlockMap(image: image, blocks: page.blocks, selected: index, open: openBlock)
                            LazyVStack(spacing: 0) {
                                ForEach(page.blocks.indices, id: \.self) { i in
                                    Button { openBlock(i) } label: {
                                        HStack {
                                            Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.white)
                                                .frame(width: 22, height: 22)
                                                .background(i == index ? AppStyle.solidBlue : Color.teal, in: Circle())
                                            Text(page.blocks[i].text).lineLimit(1).font(.subheadline)
                                            Spacer()
                                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                        }.frame(minHeight: 44).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    if i + 1 < page.blocks.count { Divider() }
                                }
                            }.padding(.horizontal, 12).surface()
                        } else { ProgressView() }
                    } else {
                        editor
                    }
                }.padding(.horizontal, 18).padding(.bottom)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppStyle.background.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                if let review {
                    HStack {
                        Button("Без замены") { closeReview() }
                        Spacer()
                        Button("Применить") { applyReview() }
                            .buttonStyle(.borderedProminent).tint(AppStyle.solidBlue)
                            .disabled(review.changes.isEmpty)
                    }
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.regularMaterial)
                }
            }
            .navigationTitle(overview && page.blocks.count > 1 ? "Фрагменты" : "Проверить текст")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") {
                        if hasChanges { confirmDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { finishEditing() }
                        .disabled(task != nil || review != nil)
                }
            }
        }
        .interactiveDismissDisabled(hasChanges || task != nil)
        .confirmationDialog("Отменить правки страницы?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Отменить правки", role: .destructive) { dismiss() }
            Button("Продолжить", role: .cancel) {}
        }
        .task {
            guard image == nil else { return }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--review-block") { overview = false; index = page.blocks.count / 2 }
            #endif
            let data = page.image
            image = await Task.detached { TextRecognizer.normalizedImage(data) }.value
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--preview-only") {
                if let flag = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--block=") }),
                   let number = Int(flag.dropFirst("--block=".count)), number > 0, number <= page.blocks.count {
                    index = number - 1
                }
                overview = ProcessInfo.processInfo.arguments.contains("--block-map")
                print("REVIEW", index + 1, page.blocks[index].bounds, page.blocks[index].text)
                fflush(stdout)
                clicks = CLIClickObserver(controls: ["block.stop", "block.select", "block.formula", "block.merge", "block.apply", "block.done", "block.open", "block.read", "block.keep", "block.zoom", "block.next", "block.previous"]) { command in
                    if command == "block.stop" { stopReading(); return }
                    guard task == nil else { return }
                    switch command {
                    case "block.merge":
                        guard let review, let args = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--replace=") }) else { return }
                        let pair = args.dropFirst("--replace=".count).split(separator: ",").compactMap { Int($0) }
                        guard pair.count == 2, review.alternatives.indices.contains(pair[1]) else { return }
                        choose(review.alternatives[pair[1]], for: pair[0])
                    case "block.formula":
                        guard let review, let i = selectedLine,
                              let formula = review.alternatives.compactMap(FragmentReview.formula).first else { return }
                        choose(formula, for: i)
                    case "block.select":
                        guard let review, review.source.count > 1 else { return }
                        selectedLine = 1
                    case "block.apply": applyReview()
                    case "block.done" where review == nil: finishEditing()
                    case "block.open": openBlock(index)
                    case "block.read" where review == nil: recognize()
                    case "block.keep": closeReview(); dismiss()
                    case "block.next" where review == nil && index + 1 < page.blocks.count: move(1)
                    case "block.previous" where review == nil && index > 0: move(-1)
                    case "block.zoom": zoom = true
                    default: break
                    }
                }
            }
            if ProcessInfo.processInfo.arguments.contains("--read-block") { recognize() }
            #endif
        }
        .onDisappear {
            if !zoom {
                task?.cancel()
                #if DEBUG
                clicks = nil
                #endif
            }
        }
    }

    @ViewBuilder
    private var editor: some View {
        if page.blocks.count > 1 {
            Button("Все фрагменты", systemImage: "rectangle.split.3x1") { overview = true }
                .font(.subheadline).disabled(task != nil || review != nil)
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .disabled(index == 0)
                Spacer()
                Text("Фрагмент \(index + 1) из \(page.blocks.count)").font(.headline)
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .disabled(index + 1 == page.blocks.count)
            }.disabled(task != nil || review != nil)
        }
        if let image, let crop = page.blocks[index].crop(from: image) {
            Button { zoom = true } label: {
                Image(decorative: crop, scale: 1).resizable().scaledToFit().frame(maxHeight: 250)
            }
            .accessibilityLabel("Увеличить фрагмент")
            .fullScreenCover(isPresented: $zoom) {
                PagePhotoViewer(image: UIImage(cgImage: crop), page: number)
            }
        }
        if let review {
            lineChoices(review)
        } else {
            Text("Текст фрагмента").font(.subheadline.bold())
            TextEditor(text: $page.blocks[index].text)
                .frame(minHeight: 145).padding(6).surface()
                .disabled(task != nil)
        }
        if review == nil, task != nil {
            HStack {
                ProgressView(stopping ? "Останавливаем…" : "Читаем рукопись…")
                Spacer()
                if !stopping { Button("Остановить", action: stopReading) }
            }
        } else if review == nil {
            Button { recognize() } label: {
                Label(model.isBusy ? "Идёт обработка" : "Сверить с фото", systemImage: "text.viewfinder")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }.buttonStyle(.bordered).disabled(model.isBusy || image == nil)
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        }
    }

    private func finishEditing() {
        for i in page.blocks.indices {
            page.blocks[i].text = page.blocks[i].text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        save(page)
        dismiss()
    }

    @ViewBuilder
    private func lineChoices(_ draft: FragmentReview) -> some View {
        Text(selectedLine == nil ? "Выберите строку для замены" : "Выберите вариант ниже или нажмите строку ещё раз")
            .font(.subheadline).foregroundStyle(AppStyle.secondary)
        VStack(spacing: 0) {
            ForEach(draft.source.indices, id: \.self) { i in
                let change = draft.changes[i]
                HStack {
                    Button {
                        selectedLine = selectedLine == i ? nil : i
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: selectedLine == i ? "largecircle.fill.circle" : change == nil ? "circle" : "checkmark.circle.fill")
                                .foregroundStyle(change == nil ? AppStyle.blue : AppStyle.green)
                            Text(verbatim: change == "" ? draft.source[i] : change ?? draft.source[i])
                                .strikethrough(change == "").multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    if change != nil {
                        Button { review?.replace(i, with: draft.source[i]) } label: {
                            Image(systemName: "arrow.uturn.backward").frame(width: 40, height: 44)
                        }.accessibilityLabel("Вернуть исходную строку")
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(selectedLine == i ? AppStyle.paleBlue : Color.clear)
                if i + 1 < draft.source.count { Divider() }
            }
        }.buttonStyle(.plain).background(AppStyle.surface).clipShape(RoundedRectangle(cornerRadius: 14))
        HStack {
            Text("Варианты замены").font(.subheadline.bold())
            Spacer()
            if let i = selectedLine {
                Button("Убрать строку") {
                    review?.replace(i, with: "")
                    selectedLine = nil
                }.font(.footnote).foregroundStyle(.red)
            }
        }
        ForEach(draft.alternatives.indices, id: \.self) { i in
            let line = draft.alternatives[i]
            Button {
                guard let target = selectedLine else { return }
                choose(line, for: target)
            } label: {
                Text(verbatim: draft.alternatives[i])
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).surface(12)
            }.buttonStyle(.plain).disabled(selectedLine == nil)
            if let formula = FragmentReview.formula(in: line), let target = selectedLine {
                Button { choose(formula, for: target) } label: {
                    Label("Только формула  \(formula)", systemImage: "function")
                        .font(.subheadline)
                }
            }
        }
    }

    private func choose(_ text: String, for target: Int) {
        review?.replace(target, with: text)
        selectedLine = nil
    }

    private func closeReview() {
        review = nil
        selectedLine = nil
    }

    private func applyReview() {
        guard let review, !review.changes.isEmpty else { return }
        page.blocks[index].text = review.result
        closeReview()
    }

    private func openBlock(_ i: Int) {
        index = i
        error = nil
        overview = false
    }

    private func move(_ step: Int) {
        index += step
        error = nil
    }

    private func stopReading() {
        guard let task, !stopping else { return }
        stopping = true
        task.cancel()
    }

    private func recognize() {
        guard let image, let crop = page.blocks[index].crop(from: image) else { return }
        error = nil
        task = Task {
            defer { task = nil; stopping = false }
            do {
                #if DEBUG
                let start = ProcessInfo.processInfo.systemUptime
                #endif
                let answer = try await model.transcribe(crop, draftText: page.blocks[index].text)
                try Task.checkCancellation()
                review = FragmentReview(text: page.blocks[index].text, proposal: answer)
                #if DEBUG
                print("QWEN_RUN", ProcessInfo.processInfo.systemUptime - start, crop.width, crop.height)
                if DebugOCR.testDirectory != nil { print(answer) }
                fflush(stdout)
                #endif
            }
            catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}

private struct DocumentCamera: UIViewControllerRepresentable {
    let finish: (Result<VNDocumentCameraScan?, Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let finish: (Result<VNDocumentCameraScan?, Error>) -> Void
        init(finish: @escaping (Result<VNDocumentCameraScan?, Error>) -> Void) { self.finish = finish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            finish(.success(scan))
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            finish(.success(nil))
        }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            finish(.failure(error))
        }
    }
}
