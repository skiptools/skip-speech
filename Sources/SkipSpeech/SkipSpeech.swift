// Copyright 2023–2026 Skip
// SPDX-License-Identifier: MPL-2.0

#if !SKIP_BRIDGE
#if canImport(Speech)
@_exported import Speech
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
