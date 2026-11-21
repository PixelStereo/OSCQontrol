import ExpoModulesCore
import Network

public class OscTransportModule: Module {
  public func definition() -> ModuleDefinition {
    Name("OscTransport")
    AsyncFunction("send") { (host: String, port: Int, bytes: [Int]) in
      guard let udpPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
        throw NSError(domain: "KadranOSC", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UDP port"])
      }
      let connection = NWConnection(host: NWEndpoint.Host(host), port: udpPort, using: .udp)
      connection.stateUpdateHandler = { state in
        if case .ready = state {
          connection.send(content: Data(bytes.map { UInt8(truncatingIfNeeded: $0) }), completion: .contentProcessed { _ in connection.cancel() })
        } else if case .failed = state { connection.cancel() }
      }
      connection.start(queue: DispatchQueue.global(qos: .userInitiated))
    }
  }
}
