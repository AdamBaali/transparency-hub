// Optional longer explanations. A local model comes first, so nothing leaves the Mac
// and nothing costs money; the Claude Code CLI is the fallback.
import Foundation

/// Any OpenAI-compatible server, such as llama.cpp's llama-server, Ollama, or LM Studio.
/// Set THUB_AI_URL or `defaults write io.github.transparency-hub aiURL <url>` to change it.
func localAIBase() -> String {
    ProcessInfo.processInfo.environment["THUB_AI_URL"]
        ?? UserDefaults.standard.string(forKey: "aiURL")
        ?? "http://127.0.0.1:8089/v1"
}

private func httpJSON(_ url: URL, body: [String: Any]? = nil, timeout: TimeInterval) -> [String: Any]? {
    var req = URLRequest(url: url, timeoutInterval: timeout)
    if let body {
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
    }
    let done = DispatchSemaphore(value: 0)
    var out: [String: Any]?
    URLSession.shared.dataTask(with: req) { data, resp, _ in
        if (resp as? HTTPURLResponse)?.statusCode == 200, let data {
            out = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + timeout + 1)
    return out
}

/// A short check, so the page only offers the button when something can answer.
func localAIAvailable() -> Bool {
    guard let url = URL(string: localAIBase() + "/models") else { return false }
    return httpJSON(url, timeout: 1) != nil
}

/// Which provider would answer now: "local model", "Claude", or nil.
func aiProvider() -> String? {
    if localAIAvailable() { return "local model" }
    return findClaude() != nil ? "Claude" : nil
}

func askAI(_ prompt: String) -> (text: String?, error: String?, provider: String) {
    if localAIAvailable(), let url = URL(string: localAIBase() + "/chat/completions") {
        let body: [String: Any] = ["messages": [["role": "user", "content": prompt]], "max_tokens": 600, "temperature": 0.2]
        if let r = httpJSON(url, body: body, timeout: 120),
           let text = ((r["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String {
            return (text, nil, "local model")
        }
        return (nil, "The local model did not answer.", "local model")
    }
    guard let claude = findClaude() else { return (nil, "No local model is running and Claude Code is not installed.", "none") }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: claude)
    p.arguments = ["-p", "--model", "sonnet", "--output-format", "text"]
    p.currentDirectoryURL = appSupportDir()
    let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
    p.standardInput = inPipe; p.standardOutput = outPipe; p.standardError = errPipe
    do {
        try p.run()
        inPipe.fileHandleForWriting.write(Data(prompt.utf8)); inPipe.fileHandleForWriting.closeFile()
        let out = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let err = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        if p.terminationStatus == 0 { return (out, nil, "Claude") }
        return (nil, (err.isEmpty ? out : err).trimmingCharacters(in: .whitespacesAndNewlines), "Claude")
    } catch {
        return (nil, error.localizedDescription, "Claude")
    }
}

/// The prompt for one report. Same for every provider, so answers are comparable.
func reportPrompt(_ r: [String: Any]) -> String {
    let rows = Array(((r["latest_rows"] as? [[String: Any]]) ?? []).prefix(25))
    let sample = (try? JSONSerialization.data(withJSONObject: rows)).map { String(decoding: $0, as: UTF8.self).prefix(7000) } ?? ""
    return """
    You explain IT monitoring to the employee who uses this Mac. A device management or security tool runs this report and sends the result to their organisation.
    Be accurate and calm. Base every claim on the SQL and data. Plain words, no em dashes, under 200 words, Markdown bullets.
    Cover: what it looks at, what it found on this Mac, why an organisation runs it, and what it cannot see.

    Report: \(str(r["title"])) (\(str(r["interval"])))
    SQL:
    \(str(r["query"]))
    Latest result sample: \(sample)
    """
}
