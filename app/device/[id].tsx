import { Ionicons } from "@expo/vector-icons";
import { router, useLocalSearchParams } from "expo-router";
import React, { useEffect, useState } from "react";
import { ActivityIndicator, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";
import { loadNamespace, type Parameter } from "../../src/query";
import { useKadran } from "../../src/store";
import { colors } from "../../src/theme";
import type { SurfaceControl } from "../../src/types";

export default function DeviceScreen() {
  const params = useLocalSearchParams<{ id: string }>();
  const { devices, addControl, controls, updateDeviceInfo, activePage } = useKadran();
  const id = decodeURIComponent(String(params.id || ""));
  const device = devices.find((item) => item.id === id);
  const [items, setItems] = useState<Parameter[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [filter, setFilter] = useState("");
  const refresh = async () => {
    if (!device) return;
    setLoading(true); setError("");
    try {
      const result = await loadNamespace(device.host, device.port);
      setItems(result.parameters);
      updateDeviceInfo(id, result.name, result.oscPort, result.wsPort, result.supportsListen);
    } catch (e) { setError(String((e as Error).message || e)); }
    finally { setLoading(false); }
  };
  useEffect(() => { if (device) void refresh(); else setLoading(false); }, [device?.id]);
  const visible = items.filter((item) => item.address.toLowerCase().includes(filter.toLowerCase()) || item.name.toLowerCase().includes(filter.toLowerCase()));
  const add = (item: Parameter, kind: SurfaceControl["kind"]) => {
    const raw = typeof item.value === "number" ? item.value : item.value === true ? 1 : item.value === false ? 0 : item.value;
    const initialIndex = kind === "choice" ? Math.max(0, item.choices.indexOf(String(raw))) : 0;
    const initial = kind === "choice" ? initialIndex / Math.max(1, item.choices.length - 1) : typeof raw === "number" ? (raw - item.min) / (item.max - item.min) : 0;
    addControl(id, item.address, item.name, kind, item.type as SurfaceControl["oscType"], item.min, item.max, initial, (item.access & 1) !== 0, activePage, item.choices);
  };
  return (
    <View style={styles.root}>
      <View style={styles.header}>
        <Pressable onPress={() => router.back()} style={styles.back}><Ionicons name="arrow-back" size={20} color={colors.text} /></Pressable>
        <View style={styles.headInfo}><Text style={styles.kicker}>OSCQUERY DEVICE</Text><Text style={styles.title} numberOfLines={1}>{device?.name || "Device"}</Text></View>
        {!!device && <Pressable onPress={() => void refresh()} style={styles.refresh}><Ionicons name="refresh" size={18} color={colors.lime} /></Pressable>}
      </View>
      <Text style={styles.host}>{device?.host}:{device?.port} HTTP · OSC {device?.oscPort || "—"}</Text>
      <TextInput value={filter} onChangeText={setFilter} placeholder="Search addresses" placeholderTextColor={colors.muted} autoCapitalize="none" style={styles.search} />
      <ScrollView contentContainerStyle={styles.list}>
        {loading && <ActivityIndicator color={colors.lime} style={{ marginTop: 40 }} />}
        {!!error && <View style={styles.error}><Text style={styles.errorTitle}>Could not read namespace</Text><Text style={styles.errorText}>{error}</Text><Text style={styles.hint}>Check that this is the device’s OSCQuery HTTP port.</Text></View>}
        {!loading && !error && visible.map((item) => {
          const added = controls.some((c) => c.deviceId === id && c.address === item.address && c.page === activePage);
          const bool = item.type === "T" || item.type === "F";
          const choice = item.type === "s";
          return (
            <View key={item.address} style={styles.parameter}>
              <View style={styles.paramText}><Text style={styles.paramName} numberOfLines={1}>{item.name}</Text><Text style={styles.address} numberOfLines={1}>{item.address}</Text></View>
              <Text style={styles.type}>{choice ? "CHOICE" : item.type}</Text>
              <Pressable disabled={added} onPress={() => add(item, choice ? "choice" : bool ? "toggle" : "fader")} style={[styles.add, added && styles.added]}><Ionicons name={added ? "checkmark" : "add"} size={17} color={added ? colors.muted : colors.bg} /></Pressable>
            </View>
          );
        })}
        {!loading && !error && items.length === 0 && <Text style={styles.hint}>No controllable parameters were found.</Text>}
      </ScrollView>
      <Pressable onPress={() => router.replace("/(tabs)")} style={styles.footer}><Text style={styles.footerText}>OPEN CONTROL SURFACE</Text><Ionicons name="arrow-forward" size={16} color={colors.bg} /></Pressable>
    </View>
  );
}
const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg, paddingTop: 58 }, header: { flexDirection: "row", alignItems: "center", paddingHorizontal: 20 },
  back: { width: 40, height: 40, borderRadius: 20, backgroundColor: colors.panel, alignItems: "center", justifyContent: "center" },
  headInfo: { flex: 1, marginLeft: 12 }, kicker: { color: colors.lime, fontSize: 8, fontWeight: "800", letterSpacing: 1.5 },
  title: { color: colors.text, fontSize: 19, fontWeight: "800", marginTop: 3 }, refresh: { padding: 10 },
  host: { color: colors.muted, fontSize: 10, paddingHorizontal: 73, marginTop: 3, marginBottom: 13 },
  search: { marginHorizontal: 18, backgroundColor: colors.panel, color: colors.text, borderColor: colors.line, borderWidth: 1, borderRadius: 13, height: 44, paddingHorizontal: 13, fontSize: 12, marginBottom: 13 },
  list: { paddingHorizontal: 18, paddingBottom: 25 }, parameter: { flexDirection: "row", alignItems: "center", backgroundColor: colors.panel, borderWidth: 1, borderColor: colors.line, borderRadius: 14, marginBottom: 8, padding: 11 },
  paramText: { flex: 1, paddingRight: 7 }, paramName: { color: colors.text, fontSize: 12, fontWeight: "700" },
  address: { color: colors.muted, fontSize: 9, marginTop: 4, fontFamily: "monospace" },
  type: { color: colors.muted, fontFamily: "monospace", fontSize: 10, marginHorizontal: 8 },
  add: { width: 32, height: 32, backgroundColor: colors.lime, borderRadius: 11, alignItems: "center", justifyContent: "center" },
  added: { backgroundColor: colors.panelRaised }, error: { backgroundColor: colors.panel, padding: 18, borderRadius: 16, marginTop: 12 },
  errorTitle: { color: colors.text, fontWeight: "700", fontSize: 14 }, errorText: { color: colors.coral, fontSize: 12, marginTop: 7 },
  hint: { color: colors.muted, fontSize: 11, lineHeight: 17, marginTop: 10 },
  footer: { margin: 18, height: 52, backgroundColor: colors.lime, borderRadius: 26, flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 8 },
  footerText: { color: colors.bg, fontSize: 10, fontWeight: "900", letterSpacing: 1 }
});
