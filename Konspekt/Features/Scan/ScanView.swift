import PhotosUI
import SwiftUI
import VisionKit

struct ScanView: View {
    @ObservedObject var model: LocalModelSession
    var onSave: ([ScannedPage], String) throws -> Void
    @StateObject private var viewModel = ScanViewModel()
    @State private var photos: [PhotosPickerItem] = []
    @State private var editing: ScannedPage?
    @State private var importTask: Task<Void, Never>?
    @State private var showCamera = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Новый конспект").font(AppStyle.heading(34)).accessibilityAddTraits(.isHeader)
                    if viewModel.pages.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "doc.viewfinder")
                                .font(.system(size: 36)).foregroundStyle(AppStyle.blue)
                            Text("Добавьте страницы").font(.headline)
                            Text("Распознаём текст с фотографий прямо на устройстве.")
                                .font(.subheadline).foregroundStyle(AppStyle.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(28).surface()
                    }
                    if !viewModel.pages.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Название").font(.subheadline.weight(.semibold))
                            TextField(viewModel.suggestedTitle, text: $viewModel.title)
                                .submitLabel(.done).padding(14).surface()
                        }
                        Text("Нажмите на страницу, чтобы проверить текст.")
                            .font(.footnote).foregroundStyle(AppStyle.secondary)
                    }
                    ForEach(Array(viewModel.pages.enumerated()), id: \.element.id) { index, page in
                        pageRow(page, number: index + 1)
                    }

                    if let error = viewModel.error {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                    sourceButtons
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
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if let progress = viewModel.progress {
                    ProgressView(value: Double(progress.current - 1), total: Double(progress.total)) {
                        Text("Распознаём страницу \(progress.current) из \(progress.total)")
                    }
                    .padding(20).background(AppStyle.background)
                } else if !viewModel.pages.isEmpty {
                    Button { save() } label: {
                        Text(viewModel.pages.allSatisfy { $0.text.isEmpty } ? "Сохранить фото" : "Создать конспект").fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppStyle.solidBlue)
                    .disabled(viewModel.isImporting)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(AppStyle.background)
                }
            }
        }
        .onDisappear { importTask?.cancel() }
        .sheet(item: $editing) { page in
            PageEditor(page: page, number: (viewModel.pages.firstIndex { $0.id == page.id } ?? 0) + 1, model: model, save: viewModel.update)
        }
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
        #if DEBUG
        .task {
            await DebugOCR.runSample(into: viewModel, save: save)
            if ProcessInfo.processInfo.arguments.contains("--review-block") { editing = viewModel.pages.first }
        }
        #endif
    }

    private func save() {
        do {
            try onSave(viewModel.pages, viewModel.title)
        } catch {
            viewModel.error = "Не удалось сохранить конспект. Проверьте свободное место и попробуйте ещё раз."
        }
    }

    private var sourceButtons: some View {
        let photoLabel = viewModel.pages.isEmpty ? "Выбрать фото" : "Добавить фото"
        return VStack(spacing: 10) {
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
            PhotosPicker(selection: $photos, maxSelectionCount: 20, selectionBehavior: .ordered, matching: .images) {
                Label(photoLabel, systemImage: "photo.on.rectangle")
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.bordered)
            #if DEBUG && targetEnvironment(simulator)
            Button("Попробовать на примере") { Task { await DebugOCR.importSample(into: viewModel) } }
                .frame(minHeight: 44)
            #endif
        }
        .disabled(viewModel.isImporting)
    }

    private func pageRow(_ page: ScannedPage, number: Int) -> some View {
        HStack(spacing: 10) {
            Button { editing = page } label: {
                HStack(spacing: 12) {
                    if let image = UIImage(data: page.image) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(width: 56, height: 74).accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Страница \(number)").font(.headline)
                        Text(page.text.isEmpty ? "Текст не найден. Добавить вручную" : page.text)
                            .font(.subheadline).foregroundStyle(page.text.isEmpty ? AppStyle.blue : AppStyle.secondary)
                            .lineLimit(3).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button("Выше", systemImage: "arrow.up") { viewModel.move(number - 1, by: -1) }
                    .disabled(number == 1)
                Button("Ниже", systemImage: "arrow.down") { viewModel.move(number - 1, by: 1) }
                    .disabled(number == viewModel.pages.count)
                Button("Убрать", systemImage: "trash", role: .destructive) { viewModel.remove(page) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }.accessibilityLabel("Действия со страницей \(number)")
        }
        .disabled(viewModel.isImporting)
        .padding(14).surface()
    }
}

private struct PageEditor: View {
    @State var page: ScannedPage
    let number: Int
    @State private var zoom = false
    @ObservedObject var model: LocalModelSession
    let save: (ScannedPage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var index = 0
    @State private var proposal: String?
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if page.blocks.count > 1 {
                        HStack {
                            Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                                .disabled(index == 0)
                            Spacer()
                            Text("Фрагмент \(index + 1) из \(page.blocks.count)").font(.headline)
                            Spacer()
                            Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                                .disabled(index + 1 == page.blocks.count)
                        }.disabled(task != nil || proposal != nil)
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
                    Text("Текст фрагмента").font(.subheadline.bold())
                    TextEditor(text: $page.blocks[index].text)
                        .frame(minHeight: 145).padding(6).surface()
                    if let proposal {
                        Text("Вариант Qwen").font(.subheadline.bold())
                        Text("Сверьте формулы и знаки с фото.").font(.footnote)
                        Text(verbatim: proposal).textSelection(.enabled).padding(14).surface()
                        HStack {
                            Button("Оставить свой") { self.proposal = nil }.buttonStyle(.bordered)
                            Button("Заменить") {
                                page.blocks[index].text = proposal
                                self.proposal = nil
                            }.buttonStyle(.borderedProminent).tint(AppStyle.solidBlue)
                        }
                    } else if let task {
                        HStack {
                            ProgressView("Читаем рукопись…")
                            Spacer()
                            Button("Остановить") { task.cancel() }
                        }
                    } else {
                        Button { recognize() } label: {
                            Label("Прочитать через Qwen", systemImage: "text.viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }.buttonStyle(.bordered).disabled(model.isBusy || image == nil)
                        if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                    }
                }.padding(.horizontal, 18).padding(.bottom)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppStyle.background.ignoresSafeArea())
            .navigationTitle("Проверить текст")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        for i in page.blocks.indices {
                            page.blocks[i].text = page.blocks[i].text.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                        save(page)
                        dismiss()
                    }.disabled(task != nil || proposal != nil)
                }
            }
        }
        .task {
            guard image == nil else { return }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--review-block") { index = page.blocks.count / 2 }
            #endif
            let data = page.image
            image = await Task.detached { TextRecognizer.normalizedImage(data) }.value
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--read-block") { recognize() }
            #endif
        }
        .onDisappear { if !zoom { task?.cancel() } }
    }

    private func move(_ step: Int) {
        index += step
        error = nil
        proposal = nil
    }

    private func recognize() {
        guard let image, let crop = page.blocks[index].crop(from: image) else { return }
        error = nil
        task = Task {
            defer { task = nil }
            do { proposal = try await model.transcribe(crop) }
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
