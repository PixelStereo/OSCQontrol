import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import React, { useEffect, useRef } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { SurfaceTile } from "../../src/components/SurfaceTile";
import { decodeOsc } from "../../src/osc";
import { loadValue } from "../../src/query";
import { useKadran } from "../../src/store";
import { colors, radius } from "../../src/theme";

export default function SurfaceScreen() {
  const { devices, controls, activeDevice, setControlValue, removeControl } = useKadran();
  const selected = controls.filter((item) => item.deviceId === activeDevice?.id);
  const controlsRef = useRef(selected);
  controlsRef.current = selected;

  useEffect(() => {
    if (!activeDevice) return;
    const device = activeDevice;
    const addresses = selected.filter((control) => control.canRead).map((control) => control.address).join(",");
    let socket: WebSocket | undefined;
    let pushing = false;
    const applyValue = (address: string, raw: number | boolean) => {
      const control = controlsRef.current.find((item) => item.address === address);
      if (!control) return;
      const value = typeof raw === "boolean" ? (raw ? 1 : 0) : (raw - control.min) / (control.max - control.min);
      if (Number.isFinite(value)) setControlValue(control.id, Math.max(0, Math.min(1, value)));
    };
    if (device.supportsListen) {
      try {
        socket = new WebSocket("ws://" + device.host + ":" + (device.wsPort || device.port) + "/");
        socket.binaryType = "arraybuffer";
        socket.onopen = () => {
          pushing = true;
          controlsRef.current.filter((control) => control.deviceId === device.id && control.canRead).forEach((control) => {
            socket?.send(JSON.stringify({ COMMAND: "LISTEN", DATA: control.address }));
          });
        };
        socket.onmessage = (event) => {
          if (event.data instanceof ArrayBuffer) {
            const decoded = decodeOsc(event.data);
            if (decoded) applyValue(decoded.address, decoded.value);
          } else if (typeof event.data === "string") {
            try {
              const packet = JSON.parse(event.data);
              if (packet.address && packet.value !== undefined) applyValue(packet.address, packet.value);
            } catch {}
          }
        };
        socket.onclose = () => { pushing = false; };
        socket.onerror = () => { pushing = false; };
      } catch { pushing = false; }
    }
    const timer = setInterval(() => {
      if (pushing) return;
      controlsRef.current.filter((control) => control.deviceId === device.id && control.canRead).forEach((control) => {
        loadValue(device.host, device.port, control.address).then((raw) => {
          if (typeof raw === "number" || typeof raw === "boolean") applyValue(control.address, raw);
        }).catch(() => undefined);
      });
    }, 1800);
    return () => { clearInterval(timer); socket?.close(); };
  }, [activeDevice?.id, selected.map((control) => control.address).join(","), activeDevice?.supportsListen]);

  return (
    <ScrollView style={styles.root} contentContainerStyle={styles.content}>
      <View style={styles.header}>
        <View><Text style={styles.kicker}>PIXEL STEREO · LIVE CONTROL</Text><Text style={styles.title}>Kadran</Text></View>
        <Pressable onPress={() => router.push("/(tabs)/devices")} style={styles.iconButton}><Ionicons name="add" size={24} color={colors.bg} /></Pressable>
      </View>
      <View style={styles.deviceCard}>
        <View style={styles.deviceIcon}><Ionicons name="radio" size={20} color={colors.lime} /></View>
        <View style={styles.deviceInfo}>
          <Text style={styles.overline}>ACTIVE DEVICE</Text>
          <Text style={styles.deviceName} numberOfLines={1}>{activeDevice?.name || "No device connected"}</Text>
          <Text style={styles.deviceMeta}>{activeDevice ? activeDevice.host + "  ·  " + (activeDevice.oscPort || activeDevice.port) : "Find an OSCQuery device on your network"}</Text>
        </View>
        <View style={[styles.signal, activeDevice && styles.signalOn]}><View style={[styles.signalDot, activeDevice && styles.signalDotOn]} /></View>
      </View>
      <View style={styles.sectionHeading}>
        <View><Text style={styles.sectionTitle}>Your surface</Text><Text style={styles.sectionSub}>{selected.length} controls · saved on this phone</Text></View>
        <Pressable onPress={() => router.push("/(tabs)/devices")}><Text style={styles.addText}>+ ADD</Text></Pressable>
      </View>
      {selected.length ? selected.map((control) => (
        <SurfaceTile key={control.id} control={control} device={activeDevice} onValue={(value) => setControlValue(control.id, value)} onRemove={() => removeControl(control.id)} />
      )) : (
        <View style={styles.empty}>
          <View style={styles.orbit}><View style={styles.orbitInner}><Ionicons name="options" size={27} color={colors.lime} /></View></View>
          <Text style={styles.emptyTitle}>{devices.length ? "Build your first surface" : "Bring your rig to life"}</Text>
          <Text style={styles.emptyCopy}>Discover a device, pick the parameters you need, and keep them one tap away.</Text>
          <Pressable onPress={() => router.push("/(tabs)/devices")} style={styles.primary}>
            <Text style={styles.primaryText}>{devices.length ? "BROWSE PARAMETERS" : "FIND DEVICES"}</Text><Ionicons name="arrow-forward" size={16} color={colors.bg} />
          </Pressable>
          <View style={styles.featureRow}><Ionicons name="wifi" size={14} color={colors.cyan} /><Text style={styles.featureText}>Local network · OSCQuery · OSC</Text></View>
        </View>
      )}
      {devices.length > 1 && <Text style={styles.footnote}>Switch active device in Devices.</Text>}
      <View style={{ height: 24 }} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg },
  content: { padding: 22, paddingTop: 64 },
  header: { flexDirection: "row", justifyContent: "space-between", alignItems: "center", marginBottom: 24 },
  kicker: { color: colors.muted, fontSize: 9, fontWeight: "800", letterSpacing: 2 },
  title: { color: colors.text, fontSize: 32, fontWeight: "800", letterSpacing: -1.5, marginTop: 5 },
  iconButton: { width: 46, height: 46, borderRadius: 23, backgroundColor: colors.lime, alignItems: "center", justifyContent: "center" },
  deviceCard: { padding: 15, borderWidth: 1, borderColor: colors.line, backgroundColor: colors.panel, borderRadius: radius.md, flexDirection: "row", alignItems: "center" },
  deviceIcon: { width: 44, height: 44, borderRadius: 14, backgroundColor: "#252D23", alignItems: "center", justifyContent: "center" },
  deviceInfo: { flex: 1, marginLeft: 13 },
  overline: { color: colors.muted, fontSize: 8, fontWeight: "800", letterSpacing: 1.4 },
  deviceName: { color: colors.text, fontSize: 14, fontWeight: "700", marginTop: 3 },
  deviceMeta: { color: colors.muted, fontSize: 10, marginTop: 3 },
  signal: { width: 10, height: 10, borderRadius: 5, backgroundColor: colors.line },
  signalOn: { backgroundColor: "#263B26" },
  signalDot: { width: 4, height: 4, borderRadius: 2, backgroundColor: colors.muted, alignSelf: "center", marginTop: 3 },
  signalDotOn: { backgroundColor: colors.lime },
  sectionHeading: { marginTop: 30, marginBottom: 14, flexDirection: "row", justifyContent: "space-between", alignItems: "center" },
  sectionTitle: { color: colors.text, fontSize: 18, fontWeight: "700" },
  sectionSub: { color: colors.muted, fontSize: 11, marginTop: 4 },
  addText: { color: colors.lime, fontSize: 11, fontWeight: "800", letterSpacing: 1 },
  empty: { minHeight: 390, padding: 25, borderWidth: 1, borderStyle: "dashed", borderColor: "#343D3E", borderRadius: radius.lg, alignItems: "center", justifyContent: "center", backgroundColor: "#0E1214" },
  orbit: { width: 74, height: 74, borderWidth: 1, borderColor: "#343D3E", borderRadius: 37, alignItems: "center", justifyContent: "center", marginBottom: 22 },
  orbitInner: { width: 52, height: 52, borderRadius: 26, backgroundColor: "#252D23", alignItems: "center", justifyContent: "center" },
  emptyTitle: { color: colors.text, fontSize: 20, fontWeight: "700", letterSpacing: -0.5 },
  emptyCopy: { color: colors.muted, textAlign: "center", lineHeight: 20, fontSize: 13, marginTop: 9, maxWidth: 260 },
  primary: { height: 50, paddingHorizontal: 18, borderRadius: 25, backgroundColor: colors.lime, flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 10, marginTop: 22 },
  primaryText: { color: colors.bg, fontSize: 10, fontWeight: "900", letterSpacing: 1 },
  featureRow: { flexDirection: "row", alignItems: "center", gap: 7, marginTop: 23 },
  featureText: { color: colors.muted, fontSize: 10 },
  footnote: { color: colors.muted, fontSize: 11, textAlign: "center", margin: 18 }
});
