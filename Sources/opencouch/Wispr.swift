import Foundation

/// Watches Wispr Flow's history so auto-send waits for the text instead of guessing a delay.
enum Wispr {
    private static let db = NSHomeDirectory() + "/Library/Application Support/Wispr Flow/flow.sqlite"

    /// Status and word count of the newest dictation that began after `start`. Never reads the transcript.
    private static func latest(since start: String) -> (status: String, words: Int)? {
        let r = run("/usr/bin/sqlite3", ["-readonly", "-cmd", ".timeout 500", db,
            "select coalesce(status,'') || '|' || coalesce(numWords,0) from History where timestamp >= '\(start)' order by timestamp desc limit 1"]).out
        let p = r.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        return p.count == 2 ? (p[0], Int(p[1]) ?? 0) : nil
    }

    /// Blocks until the dictation begun after `start` finishes. False if it had no words, was cancelled or timed out.
    static func waitForText(since start: Date, timeout: Double = 20) -> Bool {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let from = f.string(from: start), end = Date().addingTimeInterval(timeout)
        var last = "nothing new"
        while Date() < end {
            if let l = latest(since: from) {
                last = l.status
                switch l.status {
                case "formatted", "raw_transcript":
                    log("auto-send: \(l.status), \(l.words) words")
                    return l.words > 0
                case "empty", "dismissed", "no_audio":
                    log("auto-send: \(l.status)")
                    return false
                default: break // "processing" and anything else unfinished
                }
            }
            Thread.sleep(forTimeInterval: 0.15)
        }
        log("auto-send: timed out, last status: \(last)")
        return false
    }
}
