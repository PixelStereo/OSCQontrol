export type Device = { id: string; name: string; host: string; port: number; oscPort?: number; wsPort?: number; supportsListen?: boolean; status: "online" | "manual" };
export type ControlKind = "fader" | "toggle" | "trigger";
export type SurfaceControl = {
  id: string; deviceId: string; address: string; label: string; kind: ControlKind; page: string;
  value: number; min: number; max: number; oscType: "f" | "i" | "T" | "F"; canRead: boolean;
};
export type SavedState = { devices: Device[]; controls: SurfaceControl[]; pages: string[]; activePage: string };
