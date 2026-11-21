import { requireNativeModule } from "expo-modules-core";
type OscTransportModule = { send(host: string, port: number, bytes: number[]): Promise<void> };
export default requireNativeModule<OscTransportModule>("OscTransport");
