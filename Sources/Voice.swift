import AVFoundation
import Speech

/// Listens and talks through the phone or a connected Bluetooth headset.
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    private var engine = AVAudioEngine()
    private let mouth = AVSpeechSynthesizer()
    private var writer: AVSpeechSynthesizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Timer?
    private var heard = ""
    private var finish: ((Result<String, Error>) -> Void)?
    private var spoken: (() -> Void)?

    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    override init() {
        super.init()
        mouth.delegate = self
    }

    // MARK: Listening

    func listen(update: @escaping (String) -> Void, done: @escaping (Result<String, Error>) -> Void) {
        SFSpeechRecognizer.requestAuthorization { speech in
            AVAudioSession.sharedInstance().requestRecordPermission { mic in
                DispatchQueue.main.async {
                    guard speech == .authorized, mic else {
                        done(.failure(Problem("Allow the microphone and speech recognition for Pika in Settings.")))
                        return
                    }
                    do { try self.start(update, done) } catch { self.stop(); done(.failure(error)) }
                }
            }
        }
    }

    private func start(_ update: @escaping (String) -> Void, _ done: @escaping (Result<String, Error>) -> Void) throws {
        stopTalking()
        // Prefer a language that works without the internet
        let options = ["en-IN", "en-US", "en-GB"].compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }
        guard let recognizer = options.first(where: { $0.supportsOnDeviceRecognition && $0.isAvailable })
                ?? options.first(where: { $0.isAvailable }) else {
            throw Problem("Speech recognition isn't available right now.")
        }
        try useAudio(.playAndRecord, [.allowBluetooth, .defaultToSpeaker, .duckOthers])
        engine = AVAudioEngine() // picks up a headset connected since last time

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request
        heard = ""

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Problem("I can't find a microphone.") }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        engine.prepare()
        try engine.start()
        finish = done

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.request === request else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    if !text.isEmpty, text != self.heard {
                        self.heard = text
                        update(text)
                        self.wait(1.5) // stop once they've paused
                    }
                }
                if error != nil || result?.isFinal == true { self.end() }
            }
        }
        wait(7) // nothing said at all
    }

    private func wait(_ seconds: TimeInterval) {
        silence?.invalidate()
        silence = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.end() }
    }

    /// Stops listening and hands over what was heard.
    func end() {
        guard let done = finish else { return }
        finish = nil
        stop()
        done(.success(heard))
    }

    private func stop() {
        silence?.invalidate()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }

    private func useAudio(_ category: AVAudioSession.Category, _ options: AVAudioSession.CategoryOptions) throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(category, mode: .default, options: options)
        try audio.setActive(true)
    }

    // MARK: Talking

    func say(_ text: String, then: (() -> Void)? = nil) {
        stopTalking()
        try? useAudio(.playback, [.duckOthers])
        spoken = then
        let words = utterance(text)
        words.preUtteranceDelay = 0.4 // Bluetooth needs a moment to switch over
        mouth.speak(words)
    }

    func stopTalking() {
        spoken = nil
        mouth.stopSpeaking(at: .immediate)
    }

    private func utterance(_ text: String) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "en-IN") ?? AVSpeechSynthesisVoice(language: "en-US")
        return u
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            guard !self.mouth.isSpeaking else { return }
            let next = self.spoken
            self.spoken = nil
            if next == nil {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
            next?()
        }
    }

    // MARK: Spoken alerts

    /// Saves speech as a sound file, so a reminder can talk even when the app is closed.
    func record(_ text: String, name: String, done: @escaping (Bool) -> Void) {
        let folder = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Sounds")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        var file: AVAudioFile?
        var ended = false
        let finish: (Bool) -> Void = { ok in
            DispatchQueue.main.async {
                guard !ended else { return }
                ended = true
                self.writer = nil
                done(ok)
            }
        }
        let writer = AVSpeechSynthesizer()
        self.writer = writer
        writer.write(utterance(text)) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else {
                let ok = file != nil
                file = nil // closes the file
                finish(ok)
                return
            }
            do {
                if file == nil {
                    let settings: [String: Any] = [
                        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: pcm.format.sampleRate,
                        AVNumberOfChannelsKey: pcm.format.channelCount, AVLinearPCMBitDepthKey: 16,
                        AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
                    ]
                    file = try AVAudioFile(forWriting: url, settings: settings,
                                           commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved)
                }
                try file?.write(from: pcm)
            } catch { finish(false) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { finish(false) }
    }
}
