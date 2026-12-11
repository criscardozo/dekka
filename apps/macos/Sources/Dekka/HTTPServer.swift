import Foundation
import Network
import DekkaCore

/// Minimal HTTP/1.1 server on Network.framework. Everything runs on the main queue:
/// a handful of LAN clients does not need more, and it keeps the hub single-threaded.
final class HTTPServer {
    private var listener: NWListener?
    private let port: UInt16
    private let handler: (HTTPRequest, ClientConnection) -> Void
    private var connections: [ObjectIdentifier: ClientConnection] = [:]
    /// nil once listening, or why it is not. NWListener reports bind errors such as
    /// "address already in use" here, asynchronously, not by throwing from init.
    var onStatus: ((String?) -> Void)?

    init(port: UInt16, handler: @escaping (HTTPRequest, ClientConnection) -> Void) {
        self.port = port
        self.handler = handler
    }

    func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { throw ActionError.failed("Puerto inválido") }
        let listener = try NWListener(using: params, on: nwPort)
        listener.newConnectionHandler = { [weak self] nw in
            guard let self else { return }
            let client = ClientConnection(nw)
            let key = ObjectIdentifier(client)
            self.connections[key] = client
            client.onClose = { [weak self] in self?.connections[key] = nil }
            client.start { [weak self] request in self?.handler(request, client) }
        }
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.onStatus?(nil)
            case .failed(let error), .waiting(let error):
                NSLog("Dekka: listener on port \(self?.port ?? 0) failed: \(error)")
                self?.onStatus?(error.localizedDescription)
            default:
                break
            }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    func stop() {
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        connections.values.forEach { $0.close() }
        connections.removeAll()
    }
}

final class ClientConnection {
    private let nw: NWConnection
    private var buffer = Data()
    private var closed = false
    private(set) var isStreaming = false
    var onClose: (() -> Void)?

    init(_ nw: NWConnection) {
        self.nw = nw
    }

    /// The client's address, for the request log.
    var remoteAddress: String {
        guard case .hostPort(let host, _) = nw.endpoint else { return "\(nw.endpoint)" }
        return "\(host)".replacingOccurrences(of: "::ffff:", with: "")
    }

    /// Requests from this Mac itself (the Claude Code hook, debugging with curl).
    var isLoopback: Bool {
        guard case .hostPort(let host, _) = nw.endpoint else { return false }
        switch host {
        case .ipv4(let a): return a.isLoopback
        case .ipv6(let a): return a.isLoopback || "\(a)".hasSuffix("127.0.0.1")
        default: return false
        }
    }

    func start(onRequest: @escaping (HTTPRequest) -> Void) {
        nw.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.finish()
            default: break
            }
        }
        nw.start(queue: .main)
        receive(onRequest: onRequest)
    }

    /// One request per connection (`Connection: close`). Once it has been parsed,
    /// anything else the client sends is discarded rather than buffered, so neither
    /// a pipelined second request nor a chatty SSE client can grow memory.
    private var handledRequest = false

    private func receive(onRequest: @escaping (HTTPRequest) -> Void) {
        nw.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !self.handledRequest {
                self.buffer.append(data)
                // The parser caps headers at 64 KB and bodies at 1 MB; this is the
                // backstop for anything it has not rejected yet.
                if self.buffer.count > HTTPParser.maxBodyBytes + 64 * 1024 {
                    self.buffer.removeAll()
                    self.respond(.text("Request too large", status: 400))
                    return
                }
                switch HTTPParser.parse(self.buffer) {
                case .complete(let request):
                    self.handledRequest = true
                    self.buffer = Data()
                    onRequest(request)
                case .invalid:
                    self.buffer.removeAll()
                    self.respond(.text("Bad request", status: 400))
                    return
                case .incomplete:
                    break
                }
            }
            if isComplete || error != nil {
                self.close()
            } else if !self.closed {
                self.receive(onRequest: onRequest)
            }
        }
    }

    func respond(_ response: HTTPResponse) {
        guard !closed else { return }
        nw.send(content: response.serialized(), completion: .contentProcessed { [weak self] _ in
            self?.close()
        })
    }

    /// Switches the connection to Server-Sent Events. EventSource works on every
    /// iOS version an old iPad can run, unlike WebSockets on the oldest ones.
    func startEventStream() {
        guard !closed else { return }
        isStreaming = true
        let head = "HTTP/1.1 200 OK\r\n"
            + "Content-Type: text/event-stream; charset=utf-8\r\n"
            + "Cache-Control: no-cache\r\n"
            + "Connection: keep-alive\r\n"
            + "X-Accel-Buffering: no\r\n\r\n"
        // A 2 KB comment up front defeats the buffering some older browsers do
        // before they dispatch the first event.
        let padding = ":" + String(repeating: " ", count: 2048) + "\n"
        write(head + padding + "retry: 3000\n\n")
    }

    func sendEvent(_ json: Data) {
        guard isStreaming, let text = String(data: json, encoding: .utf8) else { return }
        write("data: \(text)\n\n")
    }

    func sendKeepAlive() {
        guard isStreaming else { return }
        write(": keepalive\n\n")
    }

    private func write(_ text: String) {
        guard !closed else { return }
        nw.send(content: Data(text.utf8), completion: .contentProcessed { [weak self] error in
            if error != nil { self?.close() }
        })
    }

    func close() {
        guard !closed else { return }
        nw.cancel()
        finish()
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        isStreaming = false
        onClose?()
        onClose = nil
    }

    var isClosed: Bool { closed }
}
