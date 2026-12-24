import AVFoundation

/// `./check.sh` builds and runs these. Silent, nothing on screen, no internet, nobody's data.
let checks: Set<String> = ["--hear", "--brief", "--call", "--meeting", "--parts", "--sources", "--turns", "--speed", "--shot", "--measure"]

func runChecks() {
    // What they wrote goes with them. The path is spelled out: his own folder must never be meant.
    atexit { try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("suflor-check-\(getpid())")) }
    if args.contains("--hear") { checkHearing() }
    if args.contains("--brief") { checkBriefs() }
    if args.contains("--call") { checkCall { await checkChoosing($0, $2, $3) } }
    if args.contains("--meeting") { checkCall { await checkListening($0, $1, $3) } }
    if args.contains("--turns") { checkCall { await checkTurns($0, $1, $3) } }
    if args.contains("--parts") { checkParts() }
    if args.contains("--sources") { checkSources() }
    if args.contains("--speed") { measureSpeed() }
    if args.contains("--measure") { measure() }
    if let i = args.firstIndex(of: "--shot") { drawPictures(args[i + 1]) }
}
func report(_ passed: Bool, _ name: String) { print(passed ? "PASS" : "FAIL", name) }

/// The same six seconds of voice through services that freeze, hang up, answer late or refuse, all at once and at the speed of speech.
/// Every time it has to arrive once and whole: the server numbers its words by connection, c2n1 c2n2 ...
func checkHearing() {
    let both = Keys.Service.allCases
    let storms: [(name: String, mode: String, value: String, keys: [Keys.Service], words: Int)] = [
        ("all is well, ElevenLabs", "ok", "0", [.elevenLabs], 15),
        ("all is well, OpenRouter", "ok", "0", [.openRouter], 15), ("hangs up in mid-question, OpenRouter alone", "die", "4", [.openRouter], 15),
        ("freezes in mid-question, ElevenLabs alone", "stall", "3", [.elevenLabs], 15),
        ("freezes in mid-question, the other goes on", "stall", "3", both, 15),
        ("freezes in the last half second: that much may be missing", "stall", "5.5", both, 12),
        ("hangs up in mid-question, alone", "die", "4", [.elevenLabs], 15), ("hangs up in mid-question, the other goes on", "die", "4", both, 15),
        ("final text 1.75 s late", "latecommit", "1.75", [.elevenLabs], 15),
        ("away for 9 s from mid-question on", "gone", "9", [.elevenLabs], 15),
        ("not there yet when the question is asked", "absent", "10", [.elevenLabs], 15),
        ("hangs up instead of the final text", "nofinal", "0", [.elevenLabs], 15),
    ]
    let port = 10_000 + Int(getpid()) % 1000 * 20  // below the call checks, and below 49152, where the Mac takes ports for others
    var servers: [Process] = [], ears: [Listener] = [], heard = [[(text: String, after: Double)]](repeating: [], count: storms.count)
    for (i, storm) in storms.enumerated() {
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        server.arguments = ["python3", resource("../../../tests/fake_ear.py").path, "\(port + i)", storm.mode, storm.value]
        server.standardOutput = FileHandle.nullDevice
        try! server.run()
        servers.append(server)
        let ear = Listener()
        ear.cloud.host = "ws://127.0.0.1:\(port + i)"
        ear.onUtterance = { text, ended in heard[i].append((text, ended.ago)) }
        ears.append(ear)
    }
    Task { @MainActor in
        try? await Task.sleep(for: .seconds(1))
        for (ear, storm) in zip(ears, storms) {
            Keys.Service.allCases.forEach { Keys.set(storm.keys.contains($0) ? "check" : "", for: $0) }
            ear.start(vocabulary: [])
            try? await Task.sleep(for: .milliseconds(100))  // it has read the keys
        }
        try? await Task.sleep(for: .seconds(1))
        nonisolated(unsafe) let ears = ears
        Thread.detachNewThread {
            let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
            var next = Date()
            for step in 0..<(24 * 50) {
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 960)!
                buffer.frameLength = 960
                for k in 0..<960 { buffer.floatChannelData![0][k] = step < 300 ? 0.2 * sinf(Float(step * 960 + k) * 0.05) : 0 }
                ears.forEach { $0.feed(buffer) }
                next += 0.02
                Thread.sleep(until: next)
            }
            DispatchQueue.main.async {
                for (storm, got) in zip(storms, heard) {
                    let words = (got.first?.text ?? "").split(separator: " "), start = words.first?.prefix { $0 != "n" } ?? ""
                    let isWhole = words.count >= storm.words && words.enumerated().allSatisfy { $1 == "\(start)n\($0 + 1)" }
                    report(
                        got.count == 1 && isWhole,
                        "\(storm.name): \(got.count) time, \(words.count) words, \(String(format: "%.1f", got.first?.after ?? -1)) s after the voice")
                }
                servers.forEach { $0.terminate() }
                exit(0)
            }
        }
    }
    RunLoop.main.run()
}
