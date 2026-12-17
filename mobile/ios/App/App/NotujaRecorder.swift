import AVFoundation
import UIKit

/// Natywne nagrywanie wykładu w częściach M4A (AAC, mono), niezależne od WebView.
/// WKWebView wycisza mikrofon po zablokowaniu ekranu, AVAudioRecorder z aktywną sesją audio
/// i UIBackgroundModes audio nagrywa dalej przy zablokowanym ekranie i w tle.
///
/// Gotowe części czekają na dysku, aż strona potwierdzi wysyłkę ("delete"), więc przetrwają brak internetu
/// i przeładowanie strony. Nazwa gotowej części: sesja_indeks_poczatekMs_dlugoscMs.m4a; część w trakcie
/// nagrywania ma trzy pola i nie trafia na listę. Pauza, rozmowa telefoniczna i alarm zamykają bieżącą część,
/// wznowienie zaczyna następną (po rozmowie samo, a gdy system nie pozwoli, po powrocie do aplikacji).
@MainActor
final class NotujaRecorder: NSObject, AVAudioRecorderDelegate {
    static let shared = NotujaRecorder()

    private let dir: URL
    private var recorder: AVAudioRecorder?
    private var current: URL?
    private var timer: Timer?
    /// idle, recording, paused, interrupted
    private(set) var state = "idle"
    private var session = ""
    private var title = ""
    private var index = 0
    private var baseMs = 0
    private var segmentMs = 120_000
    private var firstSegmentMs = 120_000
    private var firstSegment = true
    private var segmentStart: Date?

    var isActive: Bool { state != "idle" }

    private override init() {
        var folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("nagrania", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Nagrania są tymczasowe (do wysłania), nie trafiają do kopii iCloud.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        dir = folder
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(interruption(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(mediaReset), name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        center.addObserver(self, selector: #selector(becameActive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    /// Wywołanie ze strony (window.notujaNative.recorder). Odpowiedź zawsze przez reply.
    func call(_ method: String, _ args: [String: Any], reply: @escaping @MainActor ([String: Any]) -> Void) {
        switch method {
        case "start":
            Task { @MainActor in
                let granted = await Self.micPermission()
                reply(granted ? self.start(args) : ["ok": false, "error": "permission"])
            }
        case "pause":
            if state == "recording" {
                closeSegment()
                state = "paused"
            }
            reply(status())
        case "resume":
            reply(resume())
        case "stop":
            stop()
            reply(["ok": true])
        case "status":
            reply(status())
        case "list":
            reply(["ok": true, "segments": list()])
        case "read":
            if let url = segment(args["name"]), let data = try? Data(contentsOf: url) {
                reply(["ok": true, "data": data.base64EncodedString()])
            } else {
                reply(["ok": false, "error": "missing"])
            }
        case "delete":
            if let url = segment(args["name"]) {
                try? FileManager.default.removeItem(at: url)
            }
            reply(["ok": true])
        default:
            reply(["ok": false, "error": "unknown"])
        }
    }

    private static func micPermission() async -> Bool {
        if #available(iOS 17.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        }
        return await withCheckedContinuation { done in
            AVAudioSession.sharedInstance().requestRecordPermission { done.resume(returning: $0) }
        }
    }

    private func start(_ args: [String: Any]) -> [String: Any] {
        guard let s = args["session"] as? String, !s.isEmpty, !s.contains("_"), !s.contains("/") else {
            return ["ok": false, "error": "session"]
        }
        segmentMs = Self.clamp(args["segmentMs"], 120_000)
        title = args["title"] as? String ?? ""
        if isActive {
            // Ta sama sesja: tylko nowe ustawienia. Inna: poprzednia kończy się, jej części czekają na wysyłkę.
            if s == session { return ["ok": true] }
            stop()
        }
        firstSegmentMs = Self.clamp(args["firstSegmentMs"], segmentMs)
        session = s
        index = (args["index"] as? NSNumber)?.intValue ?? 0
        baseMs = max(0, (args["offsetMs"] as? NSNumber)?.intValue ?? 0)
        firstSegment = true
        guard activateSession(), openSegment() else {
            state = "idle"
            return ["ok": false, "error": "failed"]
        }
        state = "recording"
        startTimer()
        return ["ok": true]
    }

    private func resume() -> [String: Any] {
        if state == "recording" { return ["ok": true] }
        guard isActive else { return ["ok": false, "error": "idle"] }
        guard activateSession(), openSegment() else {
            state = "interrupted"
            return ["ok": false, "error": "failed"]
        }
        state = "recording"
        startTimer()
        return ["ok": true]
    }

    private func stop() {
        closeSegment()
        state = "idle"
        timer?.invalidate()
        timer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// mixWithOthers: muzyka czy film w innej aplikacji nie przerywa nagrania. Mikrofon zostaje wbudowany,
    /// także przy słuchawkach Bluetooth (bez allowBluetooth), bo wykład nagrywa telefon leżący na ławce.
    private func activateSession() -> Bool {
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try audio.setActive(true)
            return true
        } catch {
            NSLog("NotujaRecorder: sesja audio \(error)")
            return false
        }
    }

    private func openSegment() -> Bool {
        let url = dir.appendingPathComponent("\(session)_\(index)_\(baseMs).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 32_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 48_000,
        ]
        do {
            let r = try AVAudioRecorder(url: url, settings: settings)
            r.delegate = self
            r.isMeteringEnabled = true
            guard r.record() else {
                try? FileManager.default.removeItem(at: url)
                return false
            }
            recorder = r
            current = url
            segmentStart = Date()
            return true
        } catch {
            NSLog("NotujaRecorder: \(error)")
            return false
        }
    }

    /// Kończy bieżący plik i nadaje mu nazwę z długością (od tej chwili jest na liście).
    private func closeSegment() {
        guard let r = recorder, let url = current else { return }
        let dur = segmentElapsed()
        recorder = nil
        current = nil
        segmentStart = nil
        r.stop()
        let fm = FileManager.default
        let size = ((try? fm.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
        let done = dir.appendingPathComponent("\(session)_\(index)_\(baseMs)_\(dur).m4a")
        if size == 0 || (try? fm.moveItem(at: url, to: done)) == nil {
            try? fm.removeItem(at: url)
        }
        baseMs += dur
        index += 1
        firstSegment = false
    }

    private func segmentElapsed() -> Int {
        guard let start = segmentStart else { return 0 }
        return max(0, Int(Date().timeIntervalSince(start) * 1000))
    }

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Co sekundę: czy bieżąca część osiągnęła swoją długość.
    @objc private func tick() {
        guard state == "recording", recorder != nil else { return }
        if segmentElapsed() >= (firstSegment ? firstSegmentMs : segmentMs) {
            closeSegment()
            if !openSegment() { state = "interrupted" }
        }
    }

    private func status() -> [String: Any] {
        var level = 0.0
        if state == "recording", let r = recorder {
            r.updateMeters()
            level = min(1, pow(10, Double(r.averagePower(forChannel: 0)) / 20) * 4)
        }
        return [
            "ok": true,
            "state": state,
            "session": session,
            "title": title,
            "index": index,
            "offsetMs": baseMs,
            "elapsedMs": baseMs + segmentElapsed(),
            "segmentMs": segmentMs,
            "level": level,
        ]
    }

    private func list() -> [[String: Any]] {
        let fm = FileManager.default
        var out: [[String: Any]] = []
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasSuffix(".m4a") {
            let p = name.dropLast(4).split(separator: "_").map(String.init)
            if p.count == 3 {
                // Część urwana razem z aplikacją (bez zamknięcia pliku nie da się jej odtworzyć).
                if current?.lastPathComponent != name { try? fm.removeItem(at: dir.appendingPathComponent(name)) }
                continue
            }
            guard p.count == 4, let i = Int(p[1]), let o = Int(p[2]), let d = Int(p[3]) else { continue }
            out.append(["name": name, "session": p[0], "index": i, "offsetMs": o, "durationMs": d])
        }
        return out
    }

    /// Gotowa część o tej nazwie albo nil (nazwa spoza katalogu nagrań jest odrzucana).
    private func segment(_ value: Any?) -> URL? {
        guard let name = value as? String, name.hasSuffix(".m4a"), !name.contains("/"),
              name.split(separator: "_").count == 4 else { return nil }
        let url = dir.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func clamp(_ value: Any?, _ fallback: Int) -> Int {
        let ms = (value as? NSNumber)?.intValue ?? fallback
        return min(30 * 60_000, max(10_000, ms))
    }

    // MARK: przerwania

    /// Rozmowa, alarm, Siri: system wstrzymuje nagrywanie. Bieżąca część zostaje domknięta,
    /// a po końcu przerwy nagrywanie rusza samo w nowej części.
    @objc private nonisolated func interruption(_ note: Notification) {
        let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        Task { @MainActor in
            guard let raw, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                guard self.state == "recording" else { return }
                self.closeSegment()
                self.state = "interrupted"
            } else if self.state == "interrupted" {
                _ = self.resume()
            }
        }
    }

    /// Serwer audio systemu wystartował od nowa: stary rejestrator nie działa, zaczynamy nową część.
    @objc private nonisolated func mediaReset() {
        Task { @MainActor in
            guard self.state == "recording" else { return }
            self.closeSegment()
            self.state = "interrupted"
            _ = self.resume()
        }
    }

    /// Powrót do aplikacji po przerwie, której system nie pozwolił wznowić w tle.
    @objc private nonisolated func becameActive() {
        Task { @MainActor in
            if self.state == "interrupted" { _ = self.resume() }
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        let id = ObjectIdentifier(recorder)
        Task { @MainActor in self.recorderFailed(id) }
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        guard !flag else { return }
        let id = ObjectIdentifier(recorder)
        Task { @MainActor in self.recorderFailed(id) }
    }

    /// Rejestrator zatrzymał się sam (nie przez closeSegment): domykamy część i próbujemy nagrywać dalej.
    private func recorderFailed(_ id: ObjectIdentifier) {
        guard let r = recorder, ObjectIdentifier(r) == id, state == "recording" else { return }
        closeSegment()
        state = "interrupted"
        _ = resume()
    }
}
