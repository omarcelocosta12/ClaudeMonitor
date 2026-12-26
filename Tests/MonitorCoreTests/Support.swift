import Foundation
@testable import MonitorCore

final class TempDir {
    let url: URL
    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "cm-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    @discardableResult func write(_ path: String, _ text: String) throws -> URL {
        let f = url.appending(path: path)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: f)
        return f
    }
    func append(_ path: String, _ text: String) throws {
        let h = try FileHandle(forWritingTo: url.appending(path: path))
        try h.seekToEnd(); try h.write(contentsOf: Data(text.utf8)); try h.close()
    }
}

func claudeLine(id: String = "msg_1", request: String = "req_1", at: String = "2026-12-20T10:00:00.000Z", model: String = "claude-opus-5-6",
                input: Int = 10, w5: Int = 0, w1: Int = 1000, read: Int = 5000, output: Int = 200, extra: String = "") -> String {
    #"{"type":"assistant","timestamp":"\#(at)","requestId":"\#(request)","isSidechain":false,"message":{"id":"\#(id)","model":"\#(model)","content":[{"type":"text","text":"secret prompt"}],"usage":{"input_tokens":\#(input),"cache_creation_input_tokens":\#(w5 + w1),"cache_read_input_tokens":\#(read),"output_tokens":\#(output),"cache_creation":{"ephemeral_1h_input_tokens":\#(w1),"ephemeral_5m_input_tokens":\#(w5)},"speed":"standard","inference_geo":"global"\#(extra)}}}"# + "\n"
}

let testNow = ISO8601.parse("2026-12-20T12:00:00Z")!
let config = MonitorConfiguration(claudePlanEnabled: true)
