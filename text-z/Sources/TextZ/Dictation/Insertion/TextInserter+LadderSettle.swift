import AppKit
import AppzPasteboard
import Foundation

extension TextInserter {
    enum VerifySettleOutcome {
        case pasted
        case stop(reason: String?)
        case next
    }

    struct VerifySettleInput {
        let isLastDelivery: Bool
        let baseline: DeliveryBaseline
        let currentMarker: Int
        let deliveredCount: Int
    }

    @MainActor
    static func verifyAndSettle(
        delivery: PasteDelivery,
        config: LadderConfig,
        input: VerifySettleInput
    ) async -> (outcome: VerifySettleOutcome, classified: String) {
        let pollResult = await pollVerify(delivery: delivery, config: config, baseline: input.baseline)
        if pollResult.matched {
            scheduleClipboardRestore(on: config.pasteboard, changeCount: input.currentMarker, saving: config.savedItems)
            DebugLog.write("[insert] verify=\(pollResult.classified) attempts=\(input.deliveredCount) target=\(config.targetLabel)")
            return (.pasted, pollResult.classified)
        }
        if pollResult.classified == "mismatch" {
            return (.stop(reason: nil), pollResult.classified)
        }
        if !input.isLastDelivery {
            let outcome = await settleAfterDelivery(
                delivery: delivery,
                config: config,
                baseline: input.baseline,
                currentMarker: input.currentMarker,
                deliveredCount: input.deliveredCount
            )
            switch outcome {
            case .pasted:
                return (.pasted, pollResult.classified)
            case let .abort(reason):
                return (.stop(reason: reason), pollResult.classified)
            case .settledUnchanged:
                break
            }
        }
        return (.next, pollResult.classified)
    }

    @MainActor
    static func settleAfterDelivery(
        delivery: PasteDelivery,
        config: LadderConfig,
        baseline: DeliveryBaseline,
        currentMarker: Int,
        deliveredCount: Int
    ) async -> QuiesceOutcome {
        let quiesce = await quiesceBeforeNextDelivery(delivery: delivery, config: config, baseline: baseline)
        switch quiesce {
        case let .pasted(token):
            scheduleClipboardRestore(on: config.pasteboard, changeCount: currentMarker, saving: config.savedItems)
            DebugLog.write("[insert] verify=\(token) attempts=\(deliveredCount) target=\(config.targetLabel) quiesced=true")
            return .pasted(token)
        case let .abort(reason):
            return .abort(reason)
        case .settledUnchanged:
            return .settledUnchanged
        }
    }
}
