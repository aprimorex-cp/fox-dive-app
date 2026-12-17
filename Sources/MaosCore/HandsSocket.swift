import Foundation

public struct HandsRequest: Codable {
    public var token: String
    public var tool: String
    public var argsJSON: String
}

private func makeAddress(_ path: String) -> sockaddr_un {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8.prefix(103))
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        for (i, b) in bytes.enumerated() { raw[i] = b }
        raw[bytes.count] = 0
    }
    return addr
}

private func readLine(fd: Int32) -> Data? {
    var buf = Data()
    var byte: UInt8 = 0
    while true {
        let n = read(fd, &byte, 1)
        if n <= 0 { return buf.isEmpty ? nil : buf }
        if byte == UInt8(ascii: "\n") { return buf }
        buf.append(byte)
    }
}

private func writeAll(fd: Int32, _ data: Data) {
    data.withUnsafeBytes { raw in
        var off = 0
        while off < raw.count {
            let n = write(fd, raw.baseAddress! + off, raw.count - off)
            if n <= 0 { return }
            off += n
        }
    }
}

public final class HandsSocketServer: @unchecked Sendable {
    let path: String
    let token: String
    let handler: (String, [String: Any]) async -> HandsReply
    var fd: Int32 = -1

    public init(path: String, token: String, handler: @escaping (String, [String: Any]) async -> HandsReply) {
        self.path = path
        self.token = token
        self.handler = handler
    }

    public func start() throws {
        unlink(path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        // Os sockets aceitos herdam a opção; aplicá-la depois falha se o cliente já saiu.
        noSigPipe(fd)
        var addr = makeAddress(path)
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard ok == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else {
            close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let listener = fd
        Thread.detachNewThread { [self] in
            while true {
                let conn = accept(listener, nil, nil)
                if conn < 0 { return }
                Task.detached { await self.serve(conn) }
            }
        }
    }

    func serve(_ conn: Int32) async {
        defer { close(conn) }
        var reply = HandsReply(text: "Pedido inválido", isError: true)
        if let line = readLine(fd: conn), let req = try? JSONDecoder().decode(HandsRequest.self, from: line) {
            if req.token != token {
                reply = HandsReply(text: "Token inválido", isError: true)
            } else {
                let args = (try? JSONSerialization.jsonObject(with: Data(req.argsJSON.utf8))) as? [String: Any] ?? [:]
                reply = await handler(req.tool, args)
            }
        }
        var data = (try? JSONEncoder().encode(reply)) ?? Data()
        data.append(UInt8(ascii: "\n"))
        writeAll(fd: conn, data)
    }

    public func stop() {
        if fd >= 0 {
            shutdown(fd, SHUT_RDWR)
            close(fd)
            fd = -1
        }
        unlink(path)
    }
}

public struct HandsSocketClient: HandsClient {
    let path: String
    let token: String
    let timeoutSeconds: Int

    public init(path: String, token: String, timeoutSeconds: Int = 60) {
        self.path = path
        self.token = token
        self.timeoutSeconds = timeoutSeconds
    }

    public func call(tool: String, args: [String: Any]) async -> HandsReply {
        let argsJSON = (try? JSONSerialization.data(withJSONObject: args)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        let req = HandsRequest(token: token, tool: tool, argsJSON: argsJSON)
        let (path, timeout) = (self.path, self.timeoutSeconds)
        return await Task.detached { () -> HandsReply in
            let closed = HandsReply(text: "O app Fox Dive não está aberto.", isError: true)
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { return closed }
            defer { close(fd) }
            noSigPipe(fd)
            var tv = timeval(tv_sec: timeout, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            var addr = makeAddress(path)
            let ok = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            guard ok == 0 else { return closed }
            var data = (try? JSONEncoder().encode(req)) ?? Data()
            data.append(UInt8(ascii: "\n"))
            writeAll(fd: fd, data)
            guard let line = readLine(fd: fd), let reply = try? JSONDecoder().decode(HandsReply.self, from: line) else {
                return HandsReply(text: "O app não respondeu a tempo.", isError: true)
            }
            return reply
        }.value
    }
}

/// Escrever num socket fechado devolve erro em vez de derrubar o app com SIGPIPE.
func noSigPipe(_ fd: Int32) {
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
}
