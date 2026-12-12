import SwiftUI

struct LocalModelSettingsView: View {
    @ObservedObject var viewModel: LocalModelViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var modelToRemove: LocalModel?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Модели").font(AppStyle.heading(34)).accessibilityAddTraits(.isHeader)
                        Text("После скачивания работают без интернета.")
                            .font(.subheadline).foregroundStyle(AppStyle.secondary)
                        #if targetEnvironment(simulator)
                        Text("Для запуска модели нужен iPhone.")
                            .font(.footnote).foregroundStyle(AppStyle.secondary)
                        #endif
                    }
                    ForEach(LocalModel.available) { model in
                        modelCard(model)
                    }
                    if case let .failed(message) = viewModel.state {
                        Text(message).foregroundStyle(.red).textSelection(.enabled)
                    }
                }
                .foregroundStyle(AppStyle.ink)
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(AppStyle.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
            .confirmationDialog("Удалить файлы модели?", isPresented: Binding(
                get: { modelToRemove != nil },
                set: { if !$0 { modelToRemove = nil } }
            ), titleVisibility: .visible, presenting: modelToRemove) { model in
                Button("Удалить \(model.name)", role: .destructive) {
                    Task { await viewModel.remove(model) }
                }
            }
        }
    }

    private func modelCard(_ model: LocalModel) -> some View {
        let active = viewModel.state == .ready(model)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.name).font(.headline)
                    Text("4-bit · \(model.size)").font(.subheadline).foregroundStyle(AppStyle.secondary)
                }
                Spacer(minLength: 0)
                Menu {
                    if active {
                        Button("Выгрузить из памяти") { viewModel.unload() }
                    }
                    Button("Удалить файлы", role: .destructive) { modelToRemove = model }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Действия для \(model.name)")
                .disabled(viewModel.isBusy)
            }

            if active {
                Button {
                    Task { await viewModel.test() }
                } label: {
                    Text("Проверить модель").foregroundStyle(.white)
                }
                    .buttonStyle(.borderedProminent)
                    .tint(AppStyle.solidBlue)
                    .disabled(viewModel.isBusy)
                if let response = viewModel.testResponse { Text(response).textSelection(.enabled) }
                if viewModel.isTesting {
                    ProgressView(viewModel.testResponse == nil ? "Обрабатывает запрос…" : "Продолжает ответ…")
                        .font(.footnote)
                }
                if let error = viewModel.testError { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            } else if case let .loading(loadingModel, progress) = viewModel.state, loadingModel == model {
                ProgressView(value: progress) {
                    Text(progress >= 1 ? "Подготовка модели…" : "Загрузка · \(progress, format: .percent.precision(.fractionLength(0)))")
                        .font(.footnote)
                }
            } else {
                Button("Загрузить") { Task { await viewModel.load(model) } }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isBusy)
            }
        }
        .padding(16)
        .surface()
    }
}
