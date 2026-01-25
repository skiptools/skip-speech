// Copyright 2023–2026 Skip
// SPDX-License-Identifier: MPL-2.0

#if !SKIP_BRIDGE
#if canImport(Speech)
import Speech
import AVFoundation

// MARK: - Authorization Status

public enum SFSpeechRecognizerAuthorizationStatus: Int, Sendable {
    case notDetermined = 0
    case denied = 1
    case restricted = 2
    case authorized = 3

    init(from native: Speech.SFSpeechRecognizerAuthorizationStatus) {
        switch native {
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        case .restricted: self = .restricted
        case .authorized: self = .authorized
        @unknown default: self = .notDetermined
        }
    }
}

// MARK: - Speech Recognizer Delegate Protocol

public protocol SFSpeechRecognizerDelegate: AnyObject {
    func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool)
}

// MARK: - Speech Recognition Result

public class SFSpeechRecognitionResult {
    public let bestTranscription: SFTranscription
    public let isFinal: Bool

    init(from native: Speech.SFSpeechRecognitionResult) {
        self.bestTranscription = SFTranscription(from: native.bestTranscription)
        self.isFinal = native.isFinal
    }
}

// MARK: - Transcription

public class SFTranscription {
    public let formattedString: String

    init(from native: Speech.SFTranscription) {
        self.formattedString = native.formattedString
    }
}

// MARK: - Recognition Request

public class SFSpeechAudioBufferRecognitionRequest {
    public var shouldReportPartialResults: Bool = true

    public init() {}

    // Note: append is not needed as AVAudioEngine handles this internally
    public func append(_ buffer: Any) {}
}

// MARK: - Recognition Task

public class SFSpeechRecognitionTask {
    private var nativeTask: Speech.SFSpeechRecognitionTask?
    private var audioEngine: AVAudioEngine?
    private var nativeRequest: Speech.SFSpeechAudioBufferRecognitionRequest?

    init(task: Speech.SFSpeechRecognitionTask?, audioEngine: AVAudioEngine?, request: Speech.SFSpeechAudioBufferRecognitionRequest?) {
        self.nativeTask = task
        self.audioEngine = audioEngine
        self.nativeRequest = request
    }

    public func cancel() {
        stopAudioEngine()
        nativeTask?.cancel()
    }

    public func finish() {
        stopAudioEngine()
        nativeTask?.finish()
    }

    private func stopAudioEngine() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        nativeRequest?.endAudio()
        audioEngine = nil
    }
}

// MARK: - Speech Recognizer

public class SFSpeechRecognizer {
    private let nativeRecognizer: Speech.SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var currentTask: SFSpeechRecognitionTask?

    public weak var delegate: SFSpeechRecognizerDelegate?

    public init(locale: Locale = Locale(identifier: "en-US")) {
        self.nativeRecognizer = Speech.SFSpeechRecognizer(locale: locale)
    }

    public var isAvailable: Bool {
        return nativeRecognizer?.isAvailable ?? false
    }

    public var locale: Locale {
        return nativeRecognizer?.locale ?? Locale(identifier: "en-US")
    }

    // MARK: - Authorization

    public static func authorizationStatus() -> SFSpeechRecognizerAuthorizationStatus {
        return SFSpeechRecognizerAuthorizationStatus(from: Speech.SFSpeechRecognizer.authorizationStatus())
    }

    public static func requestAuthorization(_ handler: @escaping (SFSpeechRecognizerAuthorizationStatus) -> Void) {
        Speech.SFSpeechRecognizer.requestAuthorization { nativeStatus in
            handler(SFSpeechRecognizerAuthorizationStatus(from: nativeStatus))
        }
    }

    // MARK: - Recognition Task

    public func recognitionTask(
        with request: SFSpeechAudioBufferRecognitionRequest,
        resultHandler: @escaping (SFSpeechRecognitionResult?, Error?) -> Void
    ) -> SFSpeechRecognitionTask {
        guard let nativeRecognizer = nativeRecognizer else {
            let task = SFSpeechRecognitionTask(task: nil, audioEngine: nil, request: nil)
            resultHandler(nil, NSError(domain: "SFSpeechRecognizer", code: -1, userInfo: [NSLocalizedDescriptionKey: "Speech recognizer not available"]))
            return task
        }

        // Create native request
        let nativeRequest = Speech.SFSpeechAudioBufferRecognitionRequest()
        nativeRequest.shouldReportPartialResults = request.shouldReportPartialResults

        // Set up audio engine
        let audioEngine = AVAudioEngine()
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        // Install tap to capture audio and feed to recognizer
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            nativeRequest.append(buffer)
        }

        // Configure audio session (iOS only - macOS doesn't need this)
        #if os(iOS)
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            let task = SFSpeechRecognitionTask(task: nil, audioEngine: nil, request: nil)
            resultHandler(nil, error)
            return task
        }
        #endif

        // Start audio engine
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            let task = SFSpeechRecognitionTask(task: nil, audioEngine: nil, request: nil)
            resultHandler(nil, error)
            return task
        }

        // Start recognition task
        let nativeTask = nativeRecognizer.recognitionTask(with: nativeRequest) { result, error in
            if let error = error {
                resultHandler(nil, error)
                return
            }
            if let result = result {
                resultHandler(SFSpeechRecognitionResult(from: result), nil)
            }
        }

        let task = SFSpeechRecognitionTask(task: nativeTask, audioEngine: audioEngine, request: nativeRequest)
        self.audioEngine = audioEngine
        self.currentTask = task
        return task
    }

    public func stopListening() {
        currentTask?.finish()
    }

    public func destroy() {
        currentTask?.cancel()
        currentTask = nil
    }
}

#elseif SKIP
import Foundation
import SkipUI
import android.speech.SpeechRecognizer
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.content.Intent
import android.os.Bundle
import android.Manifest
import android.content.pm.PackageManager

// MARK: - Authorization Status

public enum SFSpeechRecognizerAuthorizationStatus: Int, Sendable {
    case notDetermined = 0
    case denied = 1
    case restricted = 2
    case authorized = 3
}

// MARK: - Speech Recognizer Delegate Protocol

public protocol SFSpeechRecognizerDelegate: AnyObject {
    func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool)
}

// MARK: - Speech Recognition Result

public class SFSpeechRecognitionResult {
    public let bestTranscription: SFTranscription
    public let isFinal: Bool

    public init(transcription: String, isFinal: Bool) {
        self.bestTranscription = SFTranscription(formattedString: transcription)
        self.isFinal = isFinal
    }
}

// MARK: - Transcription

public class SFTranscription {
    public let formattedString: String

    public init(formattedString: String) {
        self.formattedString = formattedString
    }
}

// MARK: - Recognition Request

public class SFSpeechAudioBufferRecognitionRequest {
    public var shouldReportPartialResults: Bool = true

    public init() {}

    public func append(_ buffer: Any) {
        // On Android, we don't need to append buffers manually
        // SpeechRecognizer handles audio input directly
    }
}

// MARK: - Recognition Task

public class SFSpeechRecognitionTask {
    private var isCancelled = false
    internal var recognizer: SpeechRecognizer?

    public func cancel() {
        isCancelled = true
        recognizer?.cancel()
        recognizer?.destroy()
        recognizer = nil
    }

    public func finish() {
        recognizer?.stopListening()
    }
}

// MARK: - Recognition Listener Implementation

private class SpeechRecognitionListenerImpl: RecognitionListener {
    private let resultHandler: (SFSpeechRecognitionResult?, Error?) -> Void

    init(resultHandler: @escaping (SFSpeechRecognitionResult?, Error?) -> Void) {
        self.resultHandler = resultHandler
    }

    override func onReadyForSpeech(params: Bundle?) {
        // Ready to receive speech
    }

    override func onBeginningOfSpeech() {
        // User started speaking
    }

    override func onRmsChanged(rmsdB: Float) {
        // Audio level changed
    }

    override func onBufferReceived(buffer: ByteArray?) {
        // Audio buffer received
    }

    override func onEndOfSpeech() {
        // User stopped speaking
    }

    override func onError(error: Int) {
        let errorMessage = SFSpeechRecognizer.getErrorMessage(error)
        let nsError = NSError(domain: "SFSpeechRecognizer", code: error, userInfo: [
            NSLocalizedDescriptionKey: errorMessage
        ])
        resultHandler(nil, nsError)
    }

    override func onResults(results: Bundle?) {
        let matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        if let first = matches?.get(0) {
            let transcription = first as! String
            let result = SFSpeechRecognitionResult(transcription: transcription, isFinal: true)
            resultHandler(result, nil)
        }
    }

    override func onPartialResults(partialResults: Bundle?) {
        let matches = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
        if let first = matches?.get(0) {
            let transcription = first as! String
            let result = SFSpeechRecognitionResult(transcription: transcription, isFinal: false)
            resultHandler(result, nil)
        }
    }

    override func onEvent(eventType: Int, params: Bundle?) {
        // Custom event
    }
}

// MARK: - Speech Recognizer

public class SFSpeechRecognizer {
    private var recognizer: SpeechRecognizer?
    private let context = ProcessInfo.processInfo.androidContext
    private let _locale: Locale
    private var _isAvailable: Bool = false
    private var currentTask: SFSpeechRecognitionTask?

    public weak var delegate: SFSpeechRecognizerDelegate?

    public init(locale: Locale = Locale(identifier: "en-US")) {
        self._locale = locale
        self._isAvailable = SpeechRecognizer.isRecognitionAvailable(context)
    }

    public var isAvailable: Bool {
        return _isAvailable
    }

    public var locale: Locale {
        return _locale
    }

    // MARK: - Authorization

    public static func authorizationStatus() -> SFSpeechRecognizerAuthorizationStatus {
        let context = ProcessInfo.processInfo.androidContext
        if context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED {
            return .authorized
        }
        return .notDetermined
    }

    public static func requestAuthorization(_ handler: @escaping (SFSpeechRecognizerAuthorizationStatus) -> Void) {
        // First check if already granted
        if authorizationStatus() == .authorized {
            handler(.authorized)
            return
        }

        // Request the permission using Skip's UIApplication permission handler
        Task {
            let granted = await UIApplication.shared.requestPermission(Manifest.permission.RECORD_AUDIO)
            let status: SFSpeechRecognizerAuthorizationStatus = granted ? .authorized : .denied
            handler(status)
        }
    }

    // MARK: - Recognition Task

    public func recognitionTask(
        with request: SFSpeechAudioBufferRecognitionRequest,
        resultHandler: @escaping (SFSpeechRecognitionResult?, Error?) -> Void
    ) -> SFSpeechRecognitionTask {
        let task = SFSpeechRecognitionTask()

        // Create the SpeechRecognizer on the main thread
        recognizer = SpeechRecognizer.createSpeechRecognizer(context)
        task.recognizer = recognizer

        // Create the recognition intent
        let intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        // Use canonicalIdentifier to get "de-DE" format (with hyphen) instead of "de_DE" (underscore)
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, _locale.canonicalIdentifier)
        intent.putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, request.shouldReportPartialResults)
        intent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)

        // Set up the recognition listener
        let listener = SpeechRecognitionListenerImpl(resultHandler: resultHandler)
        recognizer?.setRecognitionListener(listener)

        // Start listening
        recognizer?.startListening(intent)

        currentTask = task
        return task
    }

    internal static func getErrorMessage(_ error: Int) -> String {
        switch error {
        case SpeechRecognizer.ERROR_AUDIO:
            return "Audio recording error"
        case SpeechRecognizer.ERROR_CLIENT:
            return "Client side error"
        case SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS:
            return "Insufficient permissions"
        case SpeechRecognizer.ERROR_NETWORK:
            return "Network error"
        case SpeechRecognizer.ERROR_NETWORK_TIMEOUT:
            return "Network timeout"
        case SpeechRecognizer.ERROR_NO_MATCH:
            return "No speech match found"
        case SpeechRecognizer.ERROR_RECOGNIZER_BUSY:
            return "Recognition service busy"
        case SpeechRecognizer.ERROR_SERVER:
            return "Server error"
        case SpeechRecognizer.ERROR_SPEECH_TIMEOUT:
            return "No speech input"
        default:
            return "Unknown error"
        }
    }

    public func stopListening() {
        recognizer?.stopListening()
    }

    public func destroy() {
        recognizer?.destroy()
        recognizer = nil
    }
}
#endif
#endif
