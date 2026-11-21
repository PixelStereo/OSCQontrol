import ExpoModulesCore
import Network

public class OscTransportModule: Module {
  private let lock = NSLock()
  private var connections: [String: NWConnection] = [:]

  public func definition() -> ModuleDefinition {
    Name("OscTransport")
    AsyncFunction("send") { (host: String, port: Int, bytes: [Int]) in
      guard let udpPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
        throw NSError(domain: "KadranOSC", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UDP port"])
      }
      let key = host + ":" + String(port)
      self.lock.lock()
      var connection = self.connections[key]
      if connection == nil {
        let created = NWConnection(host: NWEndpoint.Host(host), port: udpPort, using: .udp)
        self.connections[key] = created
        connection = created
        created.stateUpdateHandler = { [weak self] state in
          if case .failed = state {
            self?.lock.lock()
            self?.connections.removeValue(forKey: key)
            self?.lock.unlock()
          }
        }
        created.start(queue: DispatchQueue.global(qos: .userInitiated))
      }
      self.lock.unlock()
      let payload = Data(bytes.map { UInt8(truncatingIfNeeded: $0) })
      connection?.send(content: payload, completion: .contentProcessed { _ in })
    }
  }
}
