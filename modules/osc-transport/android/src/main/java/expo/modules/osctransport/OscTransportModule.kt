package expo.modules.osctransport
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress

class OscTransportModule : Module() {
  override fun definition() = ModuleDefinition {
    Name("OscTransport")
    AsyncFunction("send") { host: String, port: Int, bytes: List<Int> ->
      require(port in 1..65535) { "Invalid UDP port" }
      val address = InetAddress.getByName(host)
      val payload = ByteArray(bytes.size) { bytes[it].toByte() }
      DatagramSocket().use { socket -> socket.send(DatagramPacket(payload, payload.size, address, port)) }
    }
  }
}
