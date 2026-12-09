import PhotosUI
import SwiftUI
import VisionKit

struct ScanView: View {
    var onSave: ([ScannedPage]) throws -> Void
    @StateObject private var viewModel = ScanViewModel()
    @State private var photos: [PhotosPickerItem] = []
    @State private var showCamera = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Сканировать").font(AppStyle.heading(34)).accessibilityAddTraits(.isHeader)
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
                    ForEach(Array(viewModel.pages.enumerated()), id: \.element.id) { index, page in
                        pageRow(page, number: index + 1)
                    }
                    if viewModel.isImporting { ProgressView("Распознаём текст…") }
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if !viewModel.pages.isEmpty {
                    Button { save() } label: {
                        Text("Сохранить конспект").fontWeight(.semibold)
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isImporting)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(AppStyle.background)
                }
            }
        }
        .environment(\.colorScheme, .light)
        .onChange(of: photos) { _, selected in
            guard !selected.isEmpty else { return }
            Task {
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
                    Task {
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
        .task { await DebugOCR.runSample(into: viewModel, save: save) }
        #endif
    }

    private func save() {
        do {
            try onSave(viewModel.pages)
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
            }
            #endif
            PhotosPicker(selection: $photos, maxSelectionCount: 20, selectionBehavior: .ordered, matching: .images) {
                Label("Выбрать фото", systemImage: "photo.on.rectangle")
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
        HStack(alignment: .top, spacing: 12) {
            if let image = UIImage(data: page.image) {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(width: 56, height: 70).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Страница \(number)").font(.headline)
                Text(page.text.isEmpty ? "Текст не найден" : page.text)
                    .font(.subheadline).foregroundStyle(AppStyle.secondary).lineLimit(4)
            }
            Spacer(minLength: 0)
            Button { viewModel.remove(page) } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Убрать страницу \(number)")
            .disabled(viewModel.isImporting)
        }
        .padding(14).surface()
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
