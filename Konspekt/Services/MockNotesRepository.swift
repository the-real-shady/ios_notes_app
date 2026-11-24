import Foundation
import Combine

/// In-memory demo data. It is deliberately not persisted between launches.
@MainActor
final class MockNotesRepository: ObservableObject {
    @Published private(set) var notes: [Note]

    init(notes: [Note]? = nil) {
        self.notes = notes ?? Self.examples
    }

    func addDemoScan(pageCount: Int) -> Note {
        let note = Note(
            title: "Новый конспект", subject: "Без предмета", pageCount: pageCount,
            updatedLabel: "только что", summary: ["Здесь будет краткое содержание."],
            rawText: "Здесь будет распознанный текст."
        )
        notes.insert(note, at: 0)
        return note
    }

    func note(id: UUID) -> Note? { notes.first { $0.id == id } }

    func update(_ note: Note) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        notes[index] = note
    }

    static let examples: [Note] = [
        Note(title: "Ряды Фурье", subject: "Матанализ", pageCount: 6, updatedLabel: "вчера",
             summary: ["Кусочно-гладкая 2π-периодическая функция раскладывается в тригонометрический ряд.", "В точке разрыва ряд сходится к среднему односторонних пределов.", "Равенство Парсеваля связывает сумму квадратов коэффициентов с интегралом."],
             formulas: [NoteFormula(text: "f(x) ~ a₀/2 + Σ (aₙ cos nx + bₙ sin nx)", page: 2), NoteFormula(text: "aₙ = (1/π) ∫ f(x) cos nx dx", page: 3)],
             rawText: "Ряды Фурье\n\nКусочно-гладкая периодическая функция может быть представлена в виде тригонометрического ряда.\n\nКоэффициенты ряда вычисляются с помощью интегралов."),
        Note(title: "Собственные числа", subject: "Линейная алгебра", pageCount: 4, updatedLabel: "2 дня назад", summary: ["Собственный вектор при преобразовании сохраняет направление.", "Собственные значения находятся из характеристического уравнения."], rawText: "Собственные значения и собственные векторы линейного оператора."),
        Note(title: "Графы и деревья", subject: "Дискретка", pageCount: 8, updatedLabel: "5 дней назад", summary: ["Дерево — связный граф без циклов.", "В дереве на n вершинах n − 1 ребро."], rawText: "Графы, деревья, вершины и рёбра."),
        Note(title: "Пределы функций", subject: "Матанализ", pageCount: 5, updatedLabel: "неделю назад", summary: ["Предел описывает поведение функции вблизи точки."], rawText: "Предел функции и его основные свойства.")
    ]
}
