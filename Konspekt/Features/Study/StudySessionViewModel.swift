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
        current = cards.first
        finished = cards.isEmpty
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
        guard let current else { return }
        let date = now()
        let wasLearning = current.progress.phase.isLearning
        tallies[grade, default: 0] += 1
        answers += 1

        let updated: StudyCard
        if let saved = answer(current.id, grade, date) {
            updated = saved
        } else {
            var fallback = current
            fallback.progress = StudyScheduler.schedule(current.progress, grade: grade, at: date)
            updated = fallback
        }

        var nextQueue = queue
        if !nextQueue.isEmpty { nextQueue.removeFirst() }
        if StudyScheduler.returnsWithinSession(updated.progress, at: date) {
            nextQueue.append(updated)
        } else {
            completed += 1
            if wasLearning, updated.progress.phase == .review { graduated += 1 }
        }
        queue = nextQueue
        self.current = nextQueue.first
        isRevealed = false
        if nextQueue.isEmpty {
            finished = true
            elapsed = date.timeIntervalSince(startedAt)
        }
    }
}
