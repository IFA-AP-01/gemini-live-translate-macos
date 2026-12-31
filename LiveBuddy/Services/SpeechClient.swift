import Foundation

/// A live speech session: audio goes in, captions come back through the callbacks.
protocol SpeechClient: AnyObject {
    var onInputTranscript: (@Sendable (String, String?) -> Void)? { get set }
    var onOutputTranscript: (@Sendable (String, String?) -> Void)? { get set }
    var onAudioChunk: (@Sendable (Data) -> Void)? { get set }
    var onInterimTranscript: (@Sendable (String) -> Void)? { get set }
    var onStatus: (@Sendable (String) -> Void)? { get set }
    var onGoAway: (@Sendable () -> Void)? { get set }
    var onDisconnect: (@Sendable (String) -> Void)? { get set }
    var isReady: Bool { get }

    func connect() async throws
    func sendAudio(_ data: Data, source: AudioSource) async
    func finish() async
    func close()
}
