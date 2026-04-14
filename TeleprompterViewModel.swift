import AVFoundation
import Foundation
import Speech
import SwiftUI

final class TeleprompterViewModel: NSObject, ObservableObject {
    struct StatusBanner: Equatable {
        enum Kind: Equatable {
            case live
            case info
            case error
        }

        let text: String
        let kind: Kind
    }

    private struct ScriptWord {
        let normalized: String
        let range: NSRange
    }

    private struct MatchCandidate {
        let range: Range<Int>
        let matchedLength: Int
        let distanceFromCurrent: Int

        var targetIndex: Int {
            range.upperBound - 1
        }
    }

    private enum StorageKey {
        static let scriptText = "teleprompter.scriptText"
        static let fontSize = "teleprompter.fontSize"
        static let mirrorHorizontally = "teleprompter.mirrorHorizontally"
        static let mirrorVertically = "teleprompter.mirrorVertically"
    }

    @Published var scriptText: String {
        didSet {
            persistValue(scriptText, key: StorageKey.scriptText)
            rebuildScriptWords()
        }
    }

    @Published var fontSize: CGFloat {
        didSet {
            persistValue(fontSize, key: StorageKey.fontSize)
        }
    }

    @Published var mirrorHorizontally: Bool {
        didSet {
            persistValue(mirrorHorizontally, key: StorageKey.mirrorHorizontally)
        }
    }

    @Published var mirrorVertically: Bool {
        didSet {
            persistValue(mirrorVertically, key: StorageKey.mirrorVertically)
        }
    }

    @Published var isMenuPresented = false
    @Published var isEditorPresented = false
    @Published var isTrackingSpeech = false
    @Published var highlightedWordRange: NSRange?
    @Published var statusBanner: StatusBanner?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))
    private let audioEngine = AVAudioEngine()
    private let userDefaults = UserDefaults.standard
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var scriptWords: [ScriptWord] = []
    private var currentWordIndex = 0
    private var pendingTargetIndex: Int?
    private var pendingTargetHits = 0

    override init() {
        scriptText = userDefaults.string(forKey: StorageKey.scriptText) ?? Self.defaultScript

        let storedFontSize = userDefaults.double(forKey: StorageKey.fontSize)
        fontSize = storedFontSize == 0 ? 44 : storedFontSize

        mirrorHorizontally = userDefaults.bool(forKey: StorageKey.mirrorHorizontally)
        mirrorVertically = userDefaults.bool(forKey: StorageKey.mirrorVertically)

        super.init()
        rebuildScriptWords()
    }

    deinit {
        stopTracking(keepProgress: true, keepStatusMessage: true)
    }

    func toggleTracking() {
        if isTrackingSpeech {
            stopTracking(keepProgress: true, keepStatusMessage: false)
        } else {
            requestAccessAndStartTracking()
        }
    }

    func increaseFontSize() {
        fontSize = min(fontSize + 4, 96)
    }

    func decreaseFontSize() {
        fontSize = max(fontSize - 4, 20)
    }

    func resetTracking() {
        currentWordIndex = 0
        pendingTargetIndex = nil
        pendingTargetHits = 0
        highlightedWordRange = scriptWords.first?.range

        if isTrackingSpeech {
            statusBanner = StatusBanner(text: "Позиция сброшена. Слушаю заново.", kind: .live)
        } else {
            statusBanner = nil
        }
    }

    func stopTracking(keepProgress: Bool, keepStatusMessage: Bool) {
        isTrackingSpeech = false

        if audioEngine.isRunning {
            audioEngine.stop()
        }

        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)

        if !keepProgress {
            highlightedWordRange = nil
            currentWordIndex = 0
            pendingTargetIndex = nil
            pendingTargetHits = 0
        }

        if !keepStatusMessage {
            statusBanner = nil
        }
    }

    private func requestAccessAndStartTracking() {
        guard recognizer != nil else {
            statusBanner = StatusBanner(
                text: "Русское распознавание речи на этом устройстве недоступно.",
                kind: .error
            )
            return
        }

        guard !scriptWords.isEmpty else {
            statusBanner = StatusBanner(text: "Сначала вставьте текст для суфлера.", kind: .info)
            return
        }

        SFSpeechRecognizer.requestAuthorization { [weak self] authorizationStatus in
            DispatchQueue.main.async {
                guard let self else {
                    return
                }

                guard authorizationStatus == .authorized else {
                    self.statusBanner = StatusBanner(
                        text: "Разрешите Speech Recognition в настройках iPhone.",
                        kind: .error
                    )
                    return
                }

                self.requestMicrophoneAndStart()
            }
        }
    }

    private func requestMicrophoneAndStart() {
        let handlePermission: (Bool) -> Void = { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else {
                    return
                }

                guard granted else {
                    self.statusBanner = StatusBanner(
                        text: "Разрешите доступ к микрофону в настройках iPhone.",
                        kind: .error
                    )
                    return
                }

                self.startTracking()
            }
        }

        if #available(iOS 17.0, *) {
            AVAudioApplication.requestRecordPermission(completionHandler: handlePermission)
        } else {
            AVAudioSession.sharedInstance().requestRecordPermission(handlePermission)
        }
    }

    private func startTracking() {
        stopTracking(keepProgress: false, keepStatusMessage: true)

        guard let recognizer, recognizer.isAvailable else {
            statusBanner = StatusBanner(
                text: "Распознавание речи сейчас недоступно. Попробуйте ещё раз.",
                kind: .error
            )
            return
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            let recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
            recognitionRequest.shouldReportPartialResults = true
            recognitionRequest.taskHint = .dictation
            self.recognitionRequest = recognitionRequest

            let inputNode = audioEngine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
                self?.recognitionRequest?.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()

            currentWordIndex = 0
            pendingTargetIndex = nil
            pendingTargetHits = 0
            highlightedWordRange = scriptWords.first?.range
            statusBanner = StatusBanner(text: "Слушаю речь и веду текст.", kind: .live)
            isTrackingSpeech = true

            recognitionTask = recognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self else {
                        return
                    }

                    if let result {
                        self.processTranscript(result.bestTranscription.formattedString)
                    }

                    if let error {
                        self.isTrackingSpeech = false
                        self.stopTracking(keepProgress: true, keepStatusMessage: true)
                        self.statusBanner = StatusBanner(
                            text: "Распознавание остановлено: \(error.localizedDescription)",
                            kind: .error
                        )
                    }
                }
            }
        } catch {
            stopTracking(keepProgress: false, keepStatusMessage: true)
            statusBanner = StatusBanner(
                text: "Не удалось запустить микрофон: \(error.localizedDescription)",
                kind: .error
            )
        }
    }

    private func processTranscript(_ transcript: String) {
        let recognizedWords = Self.extractNormalizedWords(from: transcript)
        guard !recognizedWords.isEmpty else {
            return
        }

        let recentWords = Array(recognizedWords.suffix(Self.recentRecognitionWindow))
        guard let candidate = findBestCandidate(for: recentWords) else {
            pendingTargetIndex = nil
            pendingTargetHits = 0
            return
        }

        let clampedTargetIndex = min(candidate.targetIndex, currentWordIndex + Self.maxAdvancePerUpdate)
        guard clampedTargetIndex >= currentWordIndex, scriptWords.indices.contains(clampedTargetIndex) else {
            return
        }

        commitCandidateIfStable(candidate, targetIndex: clampedTargetIndex)
    }

    private func commitCandidateIfStable(_ candidate: MatchCandidate, targetIndex: Int) {
        guard targetIndex > currentWordIndex else {
            pendingTargetIndex = nil
            pendingTargetHits = 0
            return
        }

        let step = targetIndex - currentWordIndex
        let requiredHits: Int

        if candidate.matchedLength >= 4 || step <= 2 {
            requiredHits = 1
        } else if step <= 5 {
            requiredHits = 2
        } else {
            requiredHits = 3
        }

        if let pendingTargetIndex, abs(pendingTargetIndex - targetIndex) <= 1 {
            pendingTargetHits += 1
        } else {
            pendingTargetIndex = targetIndex
            pendingTargetHits = 1
        }

        guard pendingTargetHits >= requiredHits else {
            return
        }

        currentWordIndex = targetIndex
        highlightedWordRange = scriptWords[targetIndex].range
        pendingTargetIndex = nil
        pendingTargetHits = 0
    }

    private func findBestCandidate(for recentWords: [String]) -> MatchCandidate? {
        guard !scriptWords.isEmpty else {
            return nil
        }

        if currentWordIndex <= 1,
           let openingCandidate = bestCandidate(
                recentWords,
                in: 0..<min(scriptWords.count, Self.startupSearchWindow),
                minimumLength: 2
           ) {
            return openingCandidate
        }

        let veryLocalLowerBound = max(0, currentWordIndex - 3)
        let veryLocalUpperBound = min(scriptWords.count, currentWordIndex + Self.veryLocalLookAhead)

        if let veryLocalCandidate = bestCandidate(
            recentWords,
            in: veryLocalLowerBound..<veryLocalUpperBound,
            minimumLength: 1,
            singleWordJumpLimit: 2
        ) {
            return veryLocalCandidate
        }

        let localLowerBound = max(0, currentWordIndex - Self.localLookBehind)
        let localUpperBound = min(scriptWords.count, currentWordIndex + Self.localLookAhead)

        return bestCandidate(
            recentWords,
            in: localLowerBound..<localUpperBound,
            minimumLength: 2
        )
    }

    private func bestCandidate(
        _ recentWords: [String],
        in searchRange: Range<Int>,
        minimumLength: Int,
        singleWordJumpLimit: Int? = nil
    ) -> MatchCandidate? {
        guard !recentWords.isEmpty, !scriptWords.isEmpty else {
            return nil
        }

        let maxLength = min(6, recentWords.count)
        guard maxLength >= minimumLength else {
            return nil
        }

        for length in stride(from: maxLength, through: minimumLength, by: -1) {
            let suffix = Array(recentWords.suffix(length))
            let upperStartIndex = min(scriptWords.count - length, searchRange.upperBound - length)

            guard upperStartIndex >= searchRange.lowerBound else {
                continue
            }

            var bestMatchForLength: MatchCandidate?

            for start in searchRange.lowerBound...upperStartIndex {
                var didMatch = true

                for offset in 0..<length where scriptWords[start + offset].normalized != suffix[offset] {
                    didMatch = false
                    break
                }

                if didMatch {
                    let targetIndex = start + length - 1

                    if targetIndex < currentWordIndex {
                        continue
                    }

                    if length == 1,
                       let singleWordJumpLimit,
                       targetIndex - currentWordIndex > singleWordJumpLimit {
                        continue
                    }

                    let candidate = MatchCandidate(
                        range: start..<(start + length),
                        matchedLength: length,
                        distanceFromCurrent: targetIndex - currentWordIndex
                    )

                    if let currentBestMatch = bestMatchForLength {
                        if candidate.distanceFromCurrent < currentBestMatch.distanceFromCurrent {
                            bestMatchForLength = candidate
                        }
                    } else {
                        bestMatchForLength = candidate
                    }
                }
            }

            if let bestMatchForLength {
                return bestMatchForLength
            }
        }

        return nil
    }

    private func rebuildScriptWords() {
        scriptWords = Self.extractWordsWithRanges(from: scriptText)

        if scriptWords.isEmpty {
            highlightedWordRange = nil
            currentWordIndex = 0
            pendingTargetIndex = nil
            pendingTargetHits = 0
            return
        }

        currentWordIndex = min(currentWordIndex, max(0, scriptWords.count - 1))

        if highlightedWordRange != nil {
            highlightedWordRange = scriptWords[currentWordIndex].range
        }
    }

    private func persistValue(_ value: Any, key: String) {
        userDefaults.set(value, forKey: key)
    }

    private static func extractWordsWithRanges(from text: String) -> [ScriptWord] {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        return wordExpression.matches(in: text, range: fullRange).compactMap { match in
            let rawWord = nsText.substring(with: match.range)
            let normalized = normalizeWord(rawWord)

            guard !normalized.isEmpty else {
                return nil
            }

            return ScriptWord(normalized: normalized, range: match.range)
        }
    }

    private static func extractNormalizedWords(from text: String) -> [String] {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        return wordExpression.matches(in: text, range: fullRange).compactMap { match in
            let rawWord = nsText.substring(with: match.range)
            let normalized = normalizeWord(rawWord)
            return normalized.isEmpty ? nil : normalized
        }
    }

    private static func normalizeWord(_ word: String) -> String {
        word
            .replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: "Ё", with: "Е")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "ru_RU"))
            .unicodeScalars
            .filter(CharacterSet.alphanumerics.contains(_:))
            .map(String.init)
            .joined()
    }

    private static let wordExpression = try! NSRegularExpression(
        pattern: #"[[:alpha:][:digit:]]+(?:['’\-][[:alpha:][:digit:]]+)*"#,
        options: []
    )

    private static let recentRecognitionWindow = 7
    private static let startupSearchWindow = 80
    private static let veryLocalLookAhead = 10
    private static let localLookBehind = 8
    private static let localLookAhead = 30
    private static let maxAdvancePerUpdate = 8

    private static let defaultScript = """
    Вставьте сюда свой текст.

    Откройте меню справа, нажмите «Редактировать текст» и вставьте нужный сценарий.
    Затем можно увеличить или уменьшить шрифт, отразить текст по горизонтали или вертикали,
    а также включить распознавание речи, чтобы приложение примерным образом подсвечивало текущее слово.
    """
}
