import Foundation

enum EngineError: LocalizedError {
    case binaryNotFound
    case remote(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .binaryNotFound: return "qr-rs engine binary not found."
        case .remote(let msg): return msg
        case .invalidResponse: return "Invalid response from qr-rs engine."
        }
    }
}

final class EngineClient: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.dujp.quickrecorder-rs.ipc")
    private var process: Process?
    private var stdinHandle: FileHandle?
    private var stdoutHandle: FileHandle?
    private var buffer = Data()
    private var counter = 0

    static func locateEngine() -> URL? {
        if let res = Bundle.main.resourceURL {
            let bundled = res.appendingPathComponent("Tools/qr-rs")
            if FileManager.default.isExecutableFile(atPath: bundled.path) {
                return bundled
            }
        }
        let devPaths = [
            "target/release/qr-rs",
            "target/debug/qr-rs",
            "../target/release/qr-rs",
            "../target/debug/qr-rs",
        ]
        for rel in devPaths {
            let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(rel)
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    private func ensureStarted() throws {
        if let proc = process, proc.isRunning {
            return
        }
        guard let binary = Self.locateEngine() else {
            throw EngineError.binaryNotFound
        }
        let proc = Process()
        proc.executableURL = binary
        proc.arguments = ["serve"]
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        self.process = proc
        self.stdinHandle = inPipe.fileHandleForWriting
        self.stdoutHandle = outPipe.fileHandleForReading
        self.buffer = Data()
    }

    func shutdown() {
        queue.sync {
            if let proc = process, proc.isRunning {
                proc.terminate()
            }
            process = nil
            stdinHandle = nil
            stdoutHandle = nil
            buffer = Data()
        }
    }

    func call<T: Decodable>(op: String, payload: Any? = nil, as type: T.Type) async throws -> T {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                do {
                    try self.ensureStarted()
                    self.counter += 1
                    let reqId = "r\(self.counter)"
                    var req: [String: Any] = ["id": reqId, "op": op]
                    if let payload = payload {
                        req["payload"] = payload
                    }
                    let reqData = try JSONSerialization.data(withJSONObject: req)
                    guard let stdin = self.stdinHandle, let stdout = self.stdoutHandle else {
                        throw EngineError.binaryNotFound
                    }
                    var line = reqData
                    line.append(0x0A)
                    stdin.write(line)

                    let respLine = try self.readLine(from: stdout)
                    guard let obj = try JSONSerialization.jsonObject(with: respLine) as? [String: Any] else {
                        throw EngineError.invalidResponse
                    }
                    if let ok = obj["ok"] as? Bool, !ok {
                        let errObj = obj["error"] as? [String: Any]
                        let msg = errObj?["message"] as? String ?? "Unknown engine error"
                        throw EngineError.remote(msg)
                    }
                    guard let dataObj = obj["data"] else {
                        throw EngineError.invalidResponse
                    }
                    let dataBytes = try JSONSerialization.data(withJSONObject: dataObj)
                    let decoded = try JSONDecoder().decode(T.self, from: dataBytes)
                    cont.resume(returning: decoded)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private func readLine(from handle: FileHandle) throws -> Data {
        while true {
            if let nl = buffer.firstIndex(of: 0x0A) {
                let line = buffer.subdata(in: 0..<nl)
                buffer.removeSubrange(0...nl)
                return line
            }
            let chunk = handle.availableData
            if chunk.isEmpty {
                throw EngineError.remote("Engine process terminated unexpectedly.")
            }
            buffer.append(chunk)
        }
    }
}
