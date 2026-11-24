import SwiftUI

struct NoteDetailView: View {
    let noteID: UUID
    @ObservedObject var repository: MockNotesRepository
    @StateObject private var viewModel = NoteDetailViewModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let note = repository.note(id: noteID) { content(note) }
            else { ContentUnavailableView("Конспект не найден", systemImage: "doc.questionmark") }
        }
        .background(AppStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func content(_ note: Note) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                HStack {
                    CircleIconButton(symbol: "chevron.left", label: "Назад") { dismiss() }
                    Spacer()
                    CircleIconButton(symbol: "pencil", label: "Редактировать текст") {
                        viewModel.draftText = note.rawText
                        viewModel.showEdit = true
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(note.subject) · \(note.pageCount) стр. · \(note.updatedLabel)")
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(AppStyle.blue)
                    Text(note.title).font(AppStyle.heading(34)).foregroundStyle(AppStyle.ink)
                }
                Picker("Раздел конспекта", selection: $viewModel.section) {
                    ForEach(NoteDetailViewModel.Section.allCases, id: \.self) { section in Text(section.rawValue).tag(section) }
                }.pickerStyle(.segmented)

                switch viewModel.section {
                case .structure: structure(note)
                case .text: textSection(note)
                case .original: originalSection(note)
                }
            }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 26)
        }
        .sheet(isPresented: $viewModel.showEdit) {
            NavigationStack {
                TextEditor(text: $viewModel.draftText).padding().navigationTitle("Текст конспекта")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Отмена") { viewModel.showEdit = false } }
                        ToolbarItem(placement: .confirmationAction) { Button("Сохранить") {
                            var edited = note
                            edited.rawText = viewModel.draftText
                            repository.update(edited)
                            viewModel.showEdit = false
                        } }
                    }
            }
        }
    }

    private func structure(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("Главное").font(AppStyle.heading(22))
                Text("Демо").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(hex: 0x404970))
                    .padding(.horizontal, 9).padding(.vertical, 4).background(AppStyle.paleBlue, in: Capsule())
            }
            VStack(alignment: .leading, spacing: 13) {
                ForEach(note.summary, id: \.self) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Text("•").foregroundStyle(AppStyle.blue).fontWeight(.bold)
                        Text(item).font(.system(size: 15)).foregroundStyle(AppStyle.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading).surface()
            if !note.formulas.isEmpty {
                Text("Формулы").font(AppStyle.heading(22)).padding(.top, 3)
                VStack(spacing: 0) {
                    ForEach(Array(note.formulas.enumerated()), id: \.element.id) { index, formula in
                        if index > 0 { Divider() }
                        Button { viewModel.showOriginal(page: formula.page) } label: {
                            HStack(alignment: .center, spacing: 8) {
                                Text(formula.text).font(.system(size: 16, weight: .semibold, design: .serif)).italic().foregroundStyle(AppStyle.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("стр. \(formula.page)").font(.system(size: 11, weight: .bold)).foregroundStyle(AppStyle.secondary)
                                    .padding(.horizontal, 8).padding(.vertical, 5).background(AppStyle.pale, in: Capsule())
                            }.padding(.vertical, 13)
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 17).surface()
            }
        }
    }

    private func textSection(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Распознанный текст").font(AppStyle.heading(22))
            Text(note.rawText).font(.system(size: 16)).lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading).padding(18).surface()
        }
    }

    private func originalSection(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Страница \(viewModel.selectedPage)").font(AppStyle.heading(22))
                Spacer()
                Button { viewModel.selectedPage = max(1, viewModel.selectedPage - 1) } label: { Image(systemName: "chevron.left") }
                    .disabled(viewModel.selectedPage <= 1)
                Text("\(viewModel.selectedPage) / \(note.pageCount)").font(.subheadline).foregroundStyle(AppStyle.secondary)
                Button { viewModel.selectedPage = min(note.pageCount, viewModel.selectedPage + 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(viewModel.selectedPage >= note.pageCount)
            }
            VStack(spacing: 20) {
                NoteThumbnail().frame(height: 160).padding(.horizontal, 20)
                Text("Пример оригинала").font(.headline)
                Text("Здесь будет снимок страницы").font(.subheadline)
                    .foregroundStyle(AppStyle.secondary).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity).padding(.vertical, 28).padding(.horizontal, 15).surface()
        }
    }
}
