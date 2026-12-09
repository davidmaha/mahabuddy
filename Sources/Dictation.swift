import Foundation
import Speech
import AVFoundation

/// Voice dictation (macOS Speech framework). Text arrives through `onText` as the user speaks.
final class Dictation {
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private(set) var running = false

    /// onText: full transcript so far. onEnd: called once when dictation stops (error message if it failed).
    func start(localeID: String, onText: @escaping (String) -> Void, onEnd: @escaping (String?) -> Void) {
        guard !running else { return }
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else { onEnd(tr("Permita o reconhecimento de fala em Ajustes do Sistema ▸ Privacidade.")); return }
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    DispatchQueue.main.async {
                        guard ok else { onEnd(tr("Permita o microfone em Ajustes do Sistema ▸ Privacidade.")); return }
                        self.begin(localeID: localeID, onText: onText, onEnd: onEnd)
                    }
                }
            }
        }
    }

    private func begin(localeID: String, onText: @escaping (String) -> Void, onEnd: @escaping (String?) -> Void) {
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: localeID)), rec.isAvailable else {
            onEnd(tr("Ditado indisponível para este idioma.")); return
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        request = req
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buf, _ in req.append(buf) }
        engine.prepare()
        do { try engine.start() } catch { cleanup(); onEnd(tr("Não consegui abrir o microfone.")); return }
        running = true
        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                if let result { onText(result.bestTranscription.formattedString) }
                if error != nil || result?.isFinal == true {
                    let wasRunning = self?.running ?? false
                    self?.cleanup()
                    if wasRunning { onEnd(nil) }
                }
            }
        }
    }

    func stop() {
        guard running else { return }
        request?.endAudio()          // lets the recognizer deliver the final text
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }

    private func cleanup() {
        running = false
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        request = nil; task?.cancel(); task = nil
    }
}
