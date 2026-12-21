import Foundation
import Network

/// TCP به IP:47777 (هات‌اسپاتِ میزبان)
final class TCPLink: Link {
    let kind: LinkKind = .tcp
    var onState: ((LinkState) -> Void)?
    var onPacket: (([UInt8]) -> Void)?

    let host: String
    private let port: UInt16
    private var conn: NWConnection?
    private var reader = PacketReader()
    private var generation = 0

    init(host: String, port: Int = 47777) {
        self.host = host
        self.port = UInt16(clamping: port)
    }

    func open() {
        close()
        generation += 1
        let gen = generation
        reader.reset()
        let params = NWParameters.tcp
        if let opts = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            opts.noDelay = true
            opts.enableKeepalive = true
            opts.keepaliveIdle = 10
            opts.connectionTimeout = 8
        }
        let c = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 47777, using: params)
        conn = c
        onState?(.connecting)
        c.stateUpdateHandler = { [weak self] st in
            guard let self = self, gen == self.generation else { return }
            switch st {
            case .ready:
                self.onState?(.up)
                self.receiveLoop(c, gen)
            case .failed, .cancelled:
                self.onState?(.down)
            case .waiting:
                // مسیر در دسترس نیست؛ هنوز تلاش می‌کند
                break
            default:
                break
            }
        }
        c.start(queue: .main)
    }

    private func receiveLoop(_ c: NWConnection, _ gen: Int) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self, gen == self.generation else { return }
            if let d = data, !d.isEmpty {
                for p in self.reader.feed([UInt8](d)) { self.onPacket?(p) }
            }
            if error != nil || isComplete {
                self.onState?(.down)
                return
            }
            self.receiveLoop(c, gen)
        }
    }

    func send(_ packet: [UInt8]) {
        conn?.send(content: Data(packet), completion: .contentProcessed { _ in })
    }

    func close() {
        generation += 1
        conn?.stateUpdateHandler = nil
        conn?.cancel()
        conn = nil
    }
}
