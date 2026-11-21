declare module "react-native-zeroconf" {
  type Service = { name: string; host?: string; port: number; ipv4?: string[] };
  export default class Zeroconf {
    on(event: "resolved", callback: (service: Service) => void): this;
    scan(options: { type: string; protocol?: "tcp" | "udp" }): void;
    stop(): void;
    removeAllListeners(): void;
  }
}
