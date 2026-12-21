import Foundation

/// WebSocket به رله: اولین پیام JSON ورود، سپس بسته‌های باینری مات.
final class RelayLink: NSObject, Link, URLSessionWebSocketDelegate {
    let kind: LinkKind = .relay
    var onState: ((LinkState) -> Void)?
    var onPacket: (([UInt8]) -> Void)?

    private let url: URL
    private let room: [UInt8]
    private let proof: [UInt8]
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var generation = 0

    init(url: URL, room: [UInt8], relayKey: [UInt8]) {
        self.url = url
        self.room = room
        self.proof = relayKey
        super.init()
    }

    func open() {
        close()
        generation += 1
        let gen = generation
        let s = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        session = s
        let t = s.webSocketTask(with: url)
        task = t
        onState?(.connecting)
        t.resume()
        let join: [String: String] = ["room": Hex.encode(room), "proof": Hex.encode(proof), "role": "client"]
        if let d = try? JSONSerialization.data(withJSONObject: join), let str = String(data: d, encoding: .utf8) {
            t.send(.string(str)) { [weak self] err in
                DispatchQueue.main.async {
                    guard let self = self, gen == self.generation else { return }
                    if err != nil { self.onState?(.down) }   // up تا رسیدنِ peer اعلام نمی‌شود
                }
            }
        }
        receive(t, gen)
    }

    private func receive(_ t: URLSessionWebSocketTask, _ gen: Int) {
        t.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, gen == self.generation else { return }
                switch result {
                case .failure:
                    self.onState?(.down)
                case .success(let msg):
                    switch msg {
                    case .data(let d): self.onPacket?([UInt8](d))
                    case .string(let str): self.control(str)
                    @unknown default: break
                    }
                    self.receive(t, gen)
                }
            }
        }
    }

    /// {"t":"joined","peer":bool} و {"t":"peer","up":bool}؛ با هر peer up، handshake از نو شروع می‌شود
    private func control(_ s: String) {
        guard let d = s.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let t = o["t"] as? String else { return }
        if t == "joined" {
            onState?((o["peer"] as? Bool) == true ? .up : .connecting)
        } else if t == "peer" {
            onState?((o["up"] as? Bool) == true ? .up : .connecting)
        }
    }

    func send(_ packet: [UInt8]) {
        task?.send(.data(Data(packet))) { _ in }
    }

    func close() {
        generation += 1
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        if webSocketTask === task { onState?(.down) }
    }
}
