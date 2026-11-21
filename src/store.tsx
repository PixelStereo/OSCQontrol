import AsyncStorage from "@react-native-async-storage/async-storage";
import Zeroconf from "react-native-zeroconf";
import React, { createContext, useContext, useEffect, useMemo, useState } from "react";
import type { Device, SavedState, SurfaceControl } from "./types";

type Store = {
  devices: Device[]; controls: SurfaceControl[]; activeDevice?: Device;
  setActiveDevice: (id: string) => void;
  addManualDevice: (name: string, host: string, port: number) => void;
  addDiscoveredDevice: (service: any) => void;
  updateDeviceInfo: (id: string, name: string, oscPort: number, wsPort: number, supportsListen: boolean) => void;
  addControl: (deviceId: string, address: string, name: string, kind: SurfaceControl["kind"], oscType: SurfaceControl["oscType"], min: number, max: number, initialValue: number, canRead: boolean) => void;
  setControlValue: (id: string, value: number) => void;
  removeControl: (id: string) => void;
};
const StoreContext = createContext<Store | null>(null);
const STORAGE_KEY = "kadran.mobile.v1";

export function StoreProvider({ children }: React.PropsWithChildren) {
  const [state, setState] = useState<SavedState>({ devices: [], controls: [] });
  const [activeId, setActiveId] = useState("");
  const [loaded, setLoaded] = useState(false);
  useEffect(() => {
    AsyncStorage.getItem(STORAGE_KEY).then((raw) => {
      if (raw) {
        const parsed = JSON.parse(raw) as SavedState;
        setState(parsed);
        setActiveId(parsed.devices[0]?.id || "");
      }
    }).catch(() => undefined).finally(() => setLoaded(true));
  }, []);
  useEffect(() => {
    if (loaded) AsyncStorage.setItem(STORAGE_KEY, JSON.stringify(state)).catch(() => undefined);
  }, [state, loaded]);

  const actions = useMemo(() => ({
    setActiveDevice: (id: string) => setActiveId(id),
    addManualDevice: (name: string, host: string, port: number) => {
      const cleanHost = host.trim();
      const device = { id: cleanHost + ":" + port, name: name.trim() || cleanHost, host: cleanHost, port, status: "manual" as const };
      setState((s) => ({ ...s, devices: [device, ...s.devices.filter((d) => d.id !== device.id)] }));
      setActiveId(device.id);
    },
    addDiscoveredDevice: (service: any) => {
      const host = service.ipv4?.[0] || service.host?.replace(/\.$/, "");
      const port = Number(service.port);
      if (!host || !port) return;
      const id = host + ":" + port;
      const device = { id, name: service.name || "OSC device", host, port, status: "online" as const };
      setState((s) => ({ ...s, devices: [device, ...s.devices.filter((d) => d.id !== id)] }));
      setActiveId((current) => current || id);
    },
    updateDeviceInfo: (id: string, name: string, oscPort: number, wsPort: number, supportsListen: boolean) => setState((s) => ({
      ...s, devices: s.devices.map((d) => d.id === id ? { ...d, name: name || d.name, oscPort, wsPort, supportsListen } : d)
    })),
    addControl: (deviceId: string, address: string, name: string, kind: SurfaceControl["kind"], oscType: SurfaceControl["oscType"], min: number, max: number, initialValue: number, canRead: boolean) => {
      const safeMin = Number.isFinite(min) ? min : 0;
      const safeMax = Number.isFinite(max) && max > safeMin ? max : safeMin + 1;
      const control: SurfaceControl = {
        id: deviceId + address, deviceId, address, label: name, kind,
        value: Math.max(0, Math.min(1, initialValue)), min: safeMin, max: safeMax, oscType, canRead
      };
      setState((s) => ({ ...s, controls: [control, ...s.controls.filter((c) => c.id !== control.id)] }));
    },
    setControlValue: (id: string, value: number) => setState((s) => ({
      ...s, controls: s.controls.map((c) => c.id === id && Math.abs(c.value - value) > 0.002 ? { ...c, value } : c)
    })),
    removeControl: (id: string) => setState((s) => ({ ...s, controls: s.controls.filter((c) => c.id !== id) }))
  }), []);

  useEffect(() => {
    if (!loaded) return;
    let discovery: any;
    try {
      discovery = new Zeroconf();
      discovery.on("resolved", (service: any) => actions.addDiscoveredDevice(service));
      discovery.scan({ type: "oscjson", protocol: "tcp" });
    } catch (error) { console.warn("Bonjour discovery unavailable", error); }
    return () => { try { discovery?.stop(); discovery?.removeAllListeners(); } catch {} };
  }, [loaded, actions]);

  const value = useMemo(() => ({ ...actions, ...state, activeDevice: state.devices.find((d) => d.id === activeId) }), [actions, state, activeId]);
  return <StoreContext.Provider value={value}>{children}</StoreContext.Provider>;
}
export function useKadran() {
  const value = useContext(StoreContext);
  if (!value) throw new Error("useKadran must be inside StoreProvider");
  return value;
}
