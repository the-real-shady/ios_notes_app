#if DEBUG
import Foundation
import MLXLMCommon
import os

enum ScanBudget {
    static func limit(text: String, pixels: Int) -> Int {
        let lines = text.split(whereSeparator: \.isNewline).count
        // Vision misses handwritten symbols. Keep a size-based floor even for empty OCR.
        let floor = 192 + min(6, pixels / 150_000) * 64
        let estimate = 128 + lines * 48 + text.count * 2
        return min(1024, max(floor, estimate))
    }
}

struct TokenLoop {
    private var tokens: [Int] = []

    mutating func append(_ token: Int) -> Int? {
        tokens.append(token)
        if tokens.count > 128 { tokens.removeFirst() }
        for period in 1...32 {
            let length = period * max(4, (24 + period - 1) / period)
            guard tokens.count >= length else { continue }
            let tail = tokens.suffix(length)
            if tail.dropFirst(period).elementsEqual(tail.dropLast(period)) {
                return period
            }
        }
        return nil
    }
}

struct ScanGeneration: GenerationTransformer {
    let period = OSAllocatedUnfairLock(initialState: 0)

    func configure(_ parameters: inout GenerateParameters) {
        parameters.temperature = 0.7
        parameters.topP = 0.8
        parameters.topK = 20
        parameters.minP = 0
        parameters.repetitionPenalty = nil
        parameters.presencePenalty = 1.0
        parameters.presenceContextSize = 64
        parameters.seed = 42
    }

    func makeHandler(wrapping base: TextToolTokenLoopHandler) -> Handler {
        Handler(base: base, period: period)
    }

    struct Handler: TokenLoopHandler {
        var base: TextToolTokenLoopHandler
        let period: OSAllocatedUnfairLock<Int>
        var loop = TokenLoop()

        var canEndForSteering: Bool { base.canEndForSteering }
        var receivesStopTokens: Bool { base.receivesStopTokens }
        var additionalStopTokenIDs: Set<Int> { base.additionalStopTokenIDs }

        mutating func onToken(
            _ token: Int, logProbabilities: DeferredTokenLogProbabilities?,
            emit: (sending Generation) -> Bool
        ) -> TokenLoopDisposition {
            let result = base.onToken(token, logProbabilities: logProbabilities, emit: emit)
            if case .more = result, let size = loop.append(token) {
                period.withLock { $0 = size }
                return .stop
            }
            return result
        }

        mutating func onStopToken(
            _ token: Int, logProbabilities: DeferredTokenLogProbabilities?,
            emit: (sending Generation) -> Bool
        ) -> TokenLoopDisposition {
            base.onStopToken(token, logProbabilities: logProbabilities, emit: emit)
        }

        mutating func onGenerationEnd(emit: (sending Generation) -> Bool) -> TokenLoopDisposition {
            base.onGenerationEnd(emit: emit)
        }

        func infoEvent(_ info: GenerateCompletionInfo) -> Generation { base.infoEvent(info) }
    }
}
#endif
