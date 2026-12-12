import Foundation

/// Планировщик интервальных повторений в духе Anki: ступени изучения,
/// выпуск в повторение, множитель легкости и повторное изучение после ошибки.
enum StudyScheduler {
    static let learningSteps: [TimeInterval] = [60, 600]
    static let graduatingIntervalDays: Double = 1
    static let easyIntervalDays: Double = 4
    static let matureIntervalDays: Double = 21
    static let maximumIntervalDays: Double = 365
    static let minimumEase: Double = 1.3
    static let maximumEase: Double = 3.0
    /// Карточка возвращается в текущее занятие, если её следующая ступень наступит почти сразу.
    static let sessionReturnHorizon: TimeInterval = 90

    static func schedule(_ progress: CardProgress, grade: StudyGrade, at now: Date) -> CardProgress {
        var result = progress
        result.answerCount += 1
        result.lastReviewed = now
        result.reviews.append(now)
        if result.reviews.count > 240 {
            result.reviews.removeFirst(result.reviews.count - 240)
        }
        switch result.phase {
        case .new:
            return scheduleNew(result, grade: grade, at: now)
        case .learning, .relearning:
            return scheduleLearning(result, grade: grade, at: now)
        case .review:
            return scheduleReview(result, grade: grade, at: now)
        }
    }

    static func intervalPreview(_ progress: CardProgress, grade: StudyGrade, at now: Date) -> String {
        let next = schedule(progress, grade: grade, at: now)
        return StudyFormat.interval(next.due?.timeIntervalSince(now) ?? 0)
    }

    /// Нужно ли показать карточку ещё раз до конца занятия.
    static func returnsWithinSession(_ progress: CardProgress, at now: Date) -> Bool {
        guard progress.phase.isLearning, let due = progress.due else { return false }
        return due.timeIntervalSince(now) <= sessionReturnHorizon
    }

    private static func scheduleNew(_ progress: CardProgress, grade: StudyGrade, at now: Date) -> CardProgress {
        var result = progress
        switch grade {
        case .again:
            result.phase = .learning
            result.step = 0
            result.intervalDays = 0
            result.due = now.addingTimeInterval(learningSteps[0])
        case .hard:
            result.phase = .learning
            result.step = 0
            result.intervalDays = 0
            let step = learningSteps[0] + (learningSteps[1] - learningSteps[0]) / 2
            result.due = now.addingTimeInterval(step)
        case .good:
            result.phase = .learning
            result.step = min(1, learningSteps.count - 1)
            result.intervalDays = 0
            result.due = now.addingTimeInterval(learningSteps[result.step])
        case .easy:
            graduate(&result, at: now, interval: easyIntervalDays)
        }
        return result
    }

    private static func scheduleLearning(_ progress: CardProgress, grade: StudyGrade, at now: Date) -> CardProgress {
        var result = progress
        let isRelearning = result.phase == .relearning
        let step = max(0, min(result.step, learningSteps.count - 1))
        switch grade {
        case .again:
            result.step = 0
            result.due = now.addingTimeInterval(learningSteps[0])
        case .hard:
            result.due = now.addingTimeInterval(learningSteps[step])
        case .good:
            if result.step + 1 < learningSteps.count {
                result.step += 1
                result.due = now.addingTimeInterval(learningSteps[result.step])
            } else {
                let interval = max(graduatingIntervalDays, isRelearning ? result.intervalDays : 0)
                graduate(&result, at: now, interval: interval)
            }
        case .easy:
            let interval = max(easyIntervalDays, isRelearning ? result.intervalDays : 0)
            graduate(&result, at: now, interval: interval)
        }
        return result
    }

    private static func scheduleReview(_ progress: CardProgress, grade: StudyGrade, at now: Date) -> CardProgress {
        var result = progress
        let interval = max(1, result.intervalDays)
        switch grade {
        case .again:
            result.phase = .relearning
            result.step = 0
            result.repetitions = 0
            result.lapses += 1
            result.ease = max(minimumEase, result.ease - 0.2)
            result.intervalDays = max(1, (interval * 0.5).rounded())
            result.due = now.addingTimeInterval(learningSteps[0])
        case .hard:
            result.ease = max(minimumEase, result.ease - 0.15)
            result.intervalDays = min(maximumIntervalDays, max(1, (interval * 1.2).rounded()))
            result.repetitions += 1
            result.due = dueDate(days: result.intervalDays, from: now)
        case .good:
            result.intervalDays = min(maximumIntervalDays, max(1, (interval * result.ease).rounded()))
            result.repetitions += 1
            result.due = dueDate(days: result.intervalDays, from: now)
        case .easy:
            result.ease = min(maximumEase, result.ease + 0.15)
            result.intervalDays = min(maximumIntervalDays, max(1, (interval * result.ease * 1.3).rounded()))
            result.repetitions += 1
            result.due = dueDate(days: result.intervalDays, from: now)
        }
        return result
    }

    private static func graduate(_ progress: inout CardProgress, at now: Date, interval: Double) {
        progress.phase = .review
        progress.intervalDays = min(maximumIntervalDays, max(1, interval))
        progress.step = 0
        progress.repetitions += 1
        progress.due = dueDate(days: progress.intervalDays, from: now)
    }

    private static func dueDate(days: Double, from now: Date) -> Date {
        now.addingTimeInterval(days * 86_400)
    }
}
