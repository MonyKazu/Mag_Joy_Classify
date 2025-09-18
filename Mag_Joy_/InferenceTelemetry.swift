import Foundation
import Network

/// 推論結果をUDP(JSON Lines)でPCへ送る軽量クライアント
final class InferenceTelemetry {
    private let host: NWEndpoint.Host
    private let port: NWEndpoint.Port
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "inference.telemetry.queue")

    init?(host: String, port: UInt16) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return nil }
        self.host = NWEndpoint.Host(host)
        self.port = nwPort
    }

    func start() {
        guard connection == nil else { return }
        let conn = NWConnection(host: host, port: port, using: .udp)
        conn.start(queue: queue)
        connection = conn
    }

    func stop() {
        connection?.cancel()
        connection = nil
    }

    /// 推論結果を JSON 1行で送信（末尾に \n を付ける）
    func sendInference(label: String,
                       probs: [String: Double],
                       x: Double? = nil, y: Double? = nil, z: Double? = nil,
                       epochMs: Int64 = Int64((Date().timeIntervalSince1970 * 1000.0).rounded())) {
        guard let conn = connection else { return }

        var payload: [String: Any] = [
            "epoch_ms": epochMs,
            "label": label,
            "probs": probs
        ]
        if let x = x, let y = y, let z = z {
            payload["x"] = x; payload["y"] = y; payload["z"] = z
        }
        guard let json = try? JSONSerialization.data(withJSONObject: payload) else { return }
        var line = json
        line.append(0x0A) // 改行

        conn.send(content: line, completion: .contentProcessed { _ in })
    }
}
