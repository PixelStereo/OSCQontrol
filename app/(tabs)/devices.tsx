import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import React, { useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";
import { useKadran } from "../../src/store";
import { colors, radius } from "../../src/theme";

export default function DevicesScreen() {
  const { devices, activeDevice, setActiveDevice, addManualDevice } = useKadran();
  const [adding, setAdding] = useState(false);
  const [name, setName] = useState("");
  const [host, setHost] = useState("");
  const [port, setPort] = useState("47802");
  const [error, setError] = useState("");
  const submit = () => {
    const n = Number(port);
    if (!host.trim() || !Number.isInteger(n) || n < 1 || n > 65535) { setError("Enter a host and a valid port."); return; }
    addManualDevice(name, host.trim(), n);
    setName(""); setHost(""); setPort("47802"); setError(""); setAdding(false);
    router.push("/device/" + encodeURIComponent(host.trim() + ":" + n));
  };
  return (
    <ScrollView style={styles.root} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
      <Text style={styles.kicker}>YOUR LOCAL NETWORK</Text>
      <Text style={styles.title}>Devices</Text>
      <Text style={styles.subtitle}>OSCQuery devices appear here when they announce themselves.</Text>
      <View style={styles.scan}><View style={styles.scanDot} /><Text style={styles.scanText}>SCANNING FOR OSCQUERY</Text><Ionicons name="wifi" size={15} color={colors.lime} /></View>
      <View style={styles.section}><Text style={styles.sectionTitle}>FOUND & SAVED</Text><Text style={styles.count}>{devices.length.toString().padStart(2, "0")}</Text></View>
      {!devices.length && <View style={styles.empty}><Ionicons name="radio-outline" size={25} color={colors.muted} /><Text style={styles.emptyTitle}>Listening for your gear</Text><Text style={styles.emptyCopy}>Make sure your controller and phone are on the same Wi-Fi network.</Text></View>}
      {devices.map((device) => (
        <Pressable key={device.id} onPress={() => { setActiveDevice(device.id); router.push("/device/" + encodeURIComponent(device.id)); }} style={[styles.device, activeDevice?.id === device.id && styles.deviceActive]}>
          <View style={styles.deviceGlyph}><Ionicons name="hardware-chip-outline" size={19} color={activeDevice?.id === device.id ? colors.lime : colors.muted} /></View>
          <View style={styles.deviceInfo}><Text style={styles.name}>{device.name}</Text><Text style={styles.meta}>{device.host}:{device.port}</Text></View>
          {activeDevice?.id === device.id && <View style={styles.activeTag}><Text style={styles.activeText}>ACTIVE</Text></View>}
          <Ionicons name="chevron-forward" size={16} color={colors.muted} />
        </Pressable>
      ))}
      {adding ? (
        <View style={styles.form}>
          <Text style={styles.formTitle}>Add by address</Text>
          <TextInput value={name} onChangeText={setName} placeholder="Name (optional)" placeholderTextColor={colors.muted} style={styles.input} />
          <TextInput value={host} onChangeText={setHost} placeholder="192.168.1.42" placeholderTextColor={colors.muted} autoCapitalize="none" autoCorrect={false} style={styles.input} />
          <TextInput value={port} onChangeText={setPort} placeholder="OSCQuery port" placeholderTextColor={colors.muted} keyboardType="number-pad" style={styles.input} />
          {!!error && <Text style={styles.error}>{error}</Text>}
          <View style={styles.formActions}><Pressable onPress={() => setAdding(false)}><Text style={styles.cancel}>CANCEL</Text></Pressable><Pressable onPress={submit} style={styles.submit}><Text style={styles.submitText}>CONNECT</Text></Pressable></View>
        </View>
      ) : (
        <Pressable onPress={() => setAdding(true)} style={styles.manual}><Ionicons name="add-circle-outline" size={19} color={colors.lime} /><Text style={styles.manualText}>ADD DEVICE BY IP ADDRESS</Text></Pressable>
      )}
      <View style={{ height: 30 }} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg }, content: { padding: 22, paddingTop: 64 },
  kicker: { color: colors.lime, fontSize: 9, fontWeight: "800", letterSpacing: 1.8 },
  title: { color: colors.text, fontSize: 32, fontWeight: "800", letterSpacing: -1.5, marginTop: 6 },
  subtitle: { color: colors.muted, fontSize: 13, lineHeight: 19, marginTop: 7, marginBottom: 19 },
  scan: { backgroundColor: "#141A17", borderRadius: 14, height: 43, paddingHorizontal: 13, flexDirection: "row", alignItems: "center", gap: 9 },
  scanDot: { width: 7, height: 7, borderRadius: 4, backgroundColor: colors.lime },
  scanText: { color: colors.lime, flex: 1, fontWeight: "800", fontSize: 9, letterSpacing: 1.2 },
  section: { marginTop: 29, marginBottom: 12, flexDirection: "row", justifyContent: "space-between" },
  sectionTitle: { color: colors.text, fontSize: 10, fontWeight: "800", letterSpacing: 1.2 },
  count: { color: colors.muted, fontSize: 10, fontFamily: "monospace" },
  empty: { padding: 24, borderRadius: radius.md, backgroundColor: colors.panel, alignItems: "center", marginBottom: 12 },
  emptyTitle: { color: colors.text, fontSize: 14, fontWeight: "700", marginTop: 12 },
  emptyCopy: { color: colors.muted, fontSize: 11, textAlign: "center", lineHeight: 17, marginTop: 5 },
  device: { flexDirection: "row", alignItems: "center", backgroundColor: colors.panel, borderWidth: 1, borderColor: colors.line, padding: 13, borderRadius: 16, marginBottom: 9 },
  deviceActive: { borderColor: "#687B42" },
  deviceGlyph: { width: 40, height: 40, borderRadius: 13, backgroundColor: colors.panelRaised, alignItems: "center", justifyContent: "center" },
  deviceInfo: { flex: 1, marginLeft: 12 }, name: { color: colors.text, fontWeight: "700", fontSize: 13 }, meta: { color: colors.muted, fontSize: 10, marginTop: 4 },
  activeTag: { backgroundColor: "#273221", paddingVertical: 5, paddingHorizontal: 7, borderRadius: 7, marginRight: 8 },
  activeText: { color: colors.lime, fontSize: 8, fontWeight: "900", letterSpacing: 1 },
  manual: { marginTop: 15, height: 52, borderWidth: 1, borderColor: colors.line, borderRadius: 16, flexDirection: "row", justifyContent: "center", alignItems: "center", gap: 9 },
  manualText: { color: colors.lime, fontSize: 10, fontWeight: "800", letterSpacing: 0.9 },
  form: { backgroundColor: colors.panel, borderColor: colors.line, borderWidth: 1, borderRadius: 19, padding: 16, marginTop: 15 },
  formTitle: { color: colors.text, fontWeight: "700", fontSize: 15, marginBottom: 12 },
  input: { backgroundColor: colors.bg, color: colors.text, borderWidth: 1, borderColor: colors.line, borderRadius: 12, height: 47, paddingHorizontal: 13, marginBottom: 9, fontSize: 13 },
  error: { color: colors.danger, fontSize: 11, marginBottom: 8 },
  formActions: { flexDirection: "row", justifyContent: "space-between", alignItems: "center", marginTop: 4 },
  cancel: { color: colors.muted, fontSize: 10, fontWeight: "800", letterSpacing: 1 },
  submit: { backgroundColor: colors.lime, borderRadius: 20, paddingVertical: 11, paddingHorizontal: 17 },
  submitText: { color: colors.bg, fontSize: 10, fontWeight: "900", letterSpacing: 1 }
});
