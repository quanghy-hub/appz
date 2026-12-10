import Foundation

/// Một lượt dictation: begin → append nhiều lần → end.
@MainActor
public protocol TranscriptionEngine: AnyObject {
    var kind: EngineKind { get }
    var onPartial: ((String) -> Void)? { get set }

    func begin(vocabulary: [String]) async throws
    func append(_ samples: [Float]) async
    func end() async throws -> String
    func cancel() async
}
