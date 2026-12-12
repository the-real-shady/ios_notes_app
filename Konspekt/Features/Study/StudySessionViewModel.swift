import Foundation

@MainActor
final class StudySessionViewModel: ObservableObject {
    let title: String
    let initialTotal: Int
    let startedAt: Date

    @Published private(set) var queue: [StudyCard] = []
    @Published private(set) var current: StudyCard?
    @Published private(set) var isRevealed = false
    @Published private(set) var completed = 0
    @Published private(set) var answers = 0
    @Published private(set) var tallies: [StudyGrade: Int] = [:]
    @Published private(set) var graduated = 0
    @Published private(set) var finished = false
    @Published private(set) var elapsed: TimeInterval = 0

    @Published var saveFailed = false

    var nextDue: Date? {
        guard current == nil else { return nil }
        return queue.compactMap(\.progress.due).min()
    }

    private let now: () -> Date
    private let answer: (UUID, StudyGrade, Date) -> StudyCard?

    init(title: String, cards: [StudyCard],
         now: @escaping () -> Date = { .now },
         answer: @escaping (UUID, StudyGrade, Date) -> StudyCard?) {
        self.title = title
        self.initialTotal = cards.count
        self.now = now
        self.answer = answer
        self.startedAt = now()
        queue = cards
        selectNext(at: startedAt)
    }

    var position: Int { min(completed + 1, initialTotal) }
    var progress: Double { initialTotal == 0 ? 1 : Double(completed) / Double(initialTotal) }
    var remaining: Int { max(0, initialTotal - completed) }

    func gradeCount(_ grade: StudyGrade) -> Int { tallies[grade] ?? 0 }

    func preview(_ grade: StudyGrade) -> String {
        guard let current else { return "—" }
        return StudyScheduler.intervalPreview(current.progress, grade: grade, at: now())
    }

    func reveal() {
        guard current != nil, !isRevealed else { return }
        isRevealed = true
    }

    func grade(_ grade: StudyGrade) {
        guard let current, isRevealed else { return }
        let date = now()
        guard let updated = answer(current.id, grade, date) else {
            saveFailed = true
            return
        }

        saveFailed = false
        tallies[grade, default: 0] += 1
        answers += 1
        queue.removeAll { $0.id == current.id }
        if StudyScheduler.returnsWithinSession(updated.progress, at: date) {
            queue.append(updated)
        } else {
            completed += 1
            if (current.progress.phase == .new || current.progress.phase == .learning),
               updated.progress.phase == .review {
                graduated += 1
            }
        }
        isRevealed = false
        selectNext(at: date)
    }

    func resumeIfDue() {
        guard current == nil, !finished else { return }
        selectNext(at: now())
    }

    private func selectNext(at date: Date) {
        current = queue.first { $0.progress.phase == .new || ($0.progress.due ?? .distantPast) <= date }
        if queue.isEmpty {
            finished = true
            elapsed = date.timeIntervalSince(startedAt)
        }
    }
}
