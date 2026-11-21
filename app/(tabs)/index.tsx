import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import React, { useEffect, useRef, useState } from "react";
import { Alert, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";
import { SurfaceTile } from "../../src/components/SurfaceTile";
import { decodeOsc } from "../../src/osc";
import { loadValue } from "../../src/query";
import { useKadran } from "../../src/store";
import { colors, radius } from "../../src/theme";

export default function SurfaceScreen() {
  const { devices, controls, activeDevice, activePage, pages, addPage, renamePage, removePage, setActivePage, setControlValue, removeControl } = useKadran();
  const selected = controls.filter((item) => item.page === activePage);
  const controlsRef = useRef(selected);
  const [addingPage, setAddingPage] = useState(false);
  const [editingPage, setEditingPage] = useState("");
  const [pageName, setPageName] = useState("");
  controlsRef.current = selected;
  const selectedSignature = selected.map((control) => control.deviceId + "|" + control.address).join(",");
  const deviceTargets = devices.filter((device) => selected.some((control) => control.deviceId === device.id && control.canRead));
  const deviceSignature = deviceTargets.map((device) => [device.id, device.host, device.port, device.wsPort, device.supportsListen].join(":")).join(",");

  useEffect(() => {
    const sockets = new Map<string, WebSocket>();
    const pushing = new Map<string, boolean>();
    const lastPoll = new Map<string, number>();
    const applyValue = (deviceId: string, address: string, raw: number | string | boolean) => {
      const control = controlsRef.current.find((item) => item.deviceId === deviceId && item.address === address);
      if (!control) return;
      const choiceIndex = typeof raw === "string" ? control.choices.indexOf(raw) : -1;
      const value = typeof raw === "string" ? (choiceIndex < 0 ? NaN : choiceIndex / Math.max(1, control.choices.length - 1)) :
        typeof raw === "boolean" ? (raw ? 1 : 0) : (raw - control.min) / (control.max - control.min);
      if (Number.isFinite(value)) setControlValue(control.id, Math.max(0, Math.min(1, value)));
    };

    deviceTargets.forEach((device) => {
      if (!device.supportsListen) return;
      try {
        const socket = new WebSocket("ws://" + device.host + ":" + (device.wsPort || device.port) + "/");
        socket.binaryType = "arraybuffer";
        sockets.set(device.id, socket);
        socket.onopen = () => {
          pushing.set(device.id, true);
          lastPoll.set(device.id, Date.now());
          controlsRef.current.filter((control) => control.deviceId === device.id && control.page === activePage && control.canRead).forEach((control) => {
            socket.send(JSON.stringify({ COMMAND: "LISTEN", DATA: control.address }));
          });
        };
        socket.onmessage = (event) => {
          if (event.data instanceof ArrayBuffer) {
            const decoded = decodeOsc(event.data);
            if (decoded) applyValue(device.id, decoded.address, decoded.value);
          } else if (typeof event.data === "string") {
            try {
              const packet = JSON.parse(event.data);
              if (packet.address && packet.value !== undefined) applyValue(device.id, packet.address, packet.value);
            } catch {}
          }
        };
        socket.onclose = () => pushing.set(device.id, false);
        socket.onerror = () => pushing.set(device.id, false);
      } catch { pushing.set(device.id, false); }
    });

    const timer = setInterval(() => {
      deviceTargets.forEach((device) => {
        if (pushing.get(device.id) && Date.now() - (lastPoll.get(device.id) || 0) < 6000) return;
        lastPoll.set(device.id, Date.now());
        controlsRef.current.filter((control) => control.deviceId === device.id && control.page === activePage && control.canRead).forEach((control) => {
          loadValue(device.host, device.port, control.address).then((raw) => {
            if (typeof raw === "number" || typeof raw === "boolean" || typeof raw === "string") applyValue(device.id, control.address, raw);
          }).catch(() => undefined);
        });
      });
    }, 1800);
    return () => { clearInterval(timer); sockets.forEach((socket) => socket.close()); };
  }, [activePage, selectedSignature, deviceSignature]);

  const createPage = () => {
    if (!pageName.trim()) return;
    addPage(pageName);
    setPageName(""); setAddingPage(false);
  };
  const savePageName = () => {
    if (!editingPage || !pageName.trim()) return;
    const duplicate = pages.some((page) => page !== editingPage && page.toLowerCase() === pageName.trim().toLowerCase());
    if (duplicate) { Alert.alert("Page name already used", "Choose a different name for this page."); return; }
    renamePage(editingPage, pageName);
    setEditingPage(""); setPageName("");
  };
  const confirmDeletePage = () => {
    if (!editingPage) return;
    Alert.alert("Delete page?", "This will also remove every control saved on " + editingPage + ".", [
      { text: "Cancel", style: "cancel" },
      { text: "Delete page", style: "destructive", onPress: () => { removePage(editingPage); setEditingPage(""); setPageName(""); } }
    ]);
  };

  return (
    <ScrollView style={styles.root} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
      <View style={styles.header}>
        <View><Text style={styles.kicker}>PIXEL STEREO · LIVE CONTROL</Text><Text style={styles.title}>Kadran</Text></View>
        <Pressable onPress={() => router.push("/(tabs)/devices")} style={styles.iconButton}><Ionicons name="add" size={24} color={colors.bg} /></Pressable>
      </View>
      <View style={styles.deviceCard}>
        <View style={styles.deviceIcon}><Ionicons name="radio" size={20} color={colors.lime} /></View>
        <View style={styles.deviceInfo}>
          <Text style={styles.overline}>SELECTED DEVICE</Text>
          <Text style={styles.deviceName} numberOfLines={1}>{activeDevice?.name || "No device connected"}</Text>
          <Text style={styles.deviceMeta}>{activeDevice ? activeDevice.host + "  ·  OSC " + (activeDevice.oscPort || activeDevice.port) : "Find an OSCQuery device on your network"}</Text>
        </View>
        <View style={[styles.signal, activeDevice && styles.signalOn]}><View style={[styles.signalDot, activeDevice && styles.signalDotOn]} /></View>
      </View>
      <ScrollView horizontal showsHorizontalScrollIndicator={false} style={styles.pages} contentContainerStyle={styles.pagesContent}>
        {pages.map((page) => <Pressable key={page} onPress={() => setActivePage(page)} onLongPress={() => { setEditingPage(page); setPageName(page); setAddingPage(false); }} style={[styles.pageChip, page === activePage && styles.pageChipActive]} accessibilityHint="Long press to rename or delete this page"><Text style={[styles.pageText, page === activePage && styles.pageTextActive]}>{page.toUpperCase()}</Text></Pressable>)}
        <Pressable onPress={() => setAddingPage((visible) => !visible)} style={styles.addPage}><Ionicons name="add" size={17} color={colors.lime} /></Pressable>
      </ScrollView>
      <Text style={styles.pageHint}>Long press a page to rename or remove it.</Text>
      {addingPage && <View style={styles.newPage}><TextInput value={pageName} onChangeText={setPageName} placeholder="New page name" placeholderTextColor={colors.muted} autoFocus style={styles.pageInput} onSubmitEditing={createPage} /><Pressable onPress={createPage} style={styles.pageSave}><Text style={styles.pageSaveText}>CREATE</Text></Pressable></View>}
      {!!editingPage && <View style={styles.newPage}><TextInput value={pageName} onChangeText={setPageName} placeholder="Page name" placeholderTextColor={colors.muted} autoFocus style={styles.pageInput} onSubmitEditing={savePageName} /><Pressable onPress={savePageName} style={styles.pageSave}><Text style={styles.pageSaveText}>SAVE</Text></Pressable>{pages.length > 1 && <Pressable accessibilityLabel="Delete page" onPress={confirmDeletePage} style={styles.deletePage}><Ionicons name="trash-outline" size={17} color={colors.coral} /></Pressable>}<Pressable onPress={() => { setEditingPage(""); setPageName(""); }} style={styles.cancelPage}><Ionicons name="close" size={18} color={colors.muted} /></Pressable></View>}

      <View style={styles.sectionHeading}>
        <View><Text style={styles.sectionTitle}>{activePage}</Text><Text style={styles.sectionSub}>{selected.length} controls · saved on this phone</Text></View>
        <Pressable onPress={() => router.push("/(tabs)/devices")}><Text style={styles.addText}>+ ADD</Text></Pressable>
      </View>
      {selected.length ? selected.map((control) => (
        <SurfaceTile key={control.id} control={control} device={devices.find((item) => item.id === control.deviceId)} onValue={(value) => setControlValue(control.id, value)} onRemove={() => removeControl(control.id)} />
      )) : (
        <View style={styles.empty}>
          <View style={styles.orbit}><View style={styles.orbitInner}><Ionicons name="options" size={27} color={colors.lime} /></View></View>
          <Text style={styles.emptyTitle}>{devices.length ? "Build this surface" : "Bring your rig to life"}</Text>
          <Text style={styles.emptyCopy}>Discover a device, pick the parameters you need, and keep them one tap away.</Text>
          <Pressable onPress={() => router.push("/(tabs)/devices")} style={styles.primary}><Text style={styles.primaryText}>{devices.length ? "BROWSE PARAMETERS" : "FIND DEVICES"}</Text><Ionicons name="arrow-forward" size={16} color={colors.bg} /></Pressable>
          <View style={styles.featureRow}><Ionicons name="wifi" size={14} color={colors.cyan} /><Text style={styles.featureText}>Local network · OSCQuery · OSC</Text></View>
        </View>
      )}
      {devices.length > 1 && <Text style={styles.footnote}>Add controls from different devices to the same page.</Text>}
      <View style={{ height: 24 }} />
    </ScrollView>
  );
}
const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg }, content: { padding: 22, paddingTop: 64 },
  header: { flexDirection: "row", justifyContent: "space-between", alignItems: "center", marginBottom: 24 },
  kicker: { color: colors.muted, fontSize: 9, fontWeight: "800", letterSpacing: 2 }, title: { color: colors.text, fontSize: 32, fontWeight: "800", letterSpacing: -1.5, marginTop: 5 },
  iconButton: { width: 46, height: 46, borderRadius: 23, backgroundColor: colors.lime, alignItems: "center", justifyContent: "center" },
  deviceCard: { padding: 15, borderWidth: 1, borderColor: colors.line, backgroundColor: colors.panel, borderRadius: radius.md, flexDirection: "row", alignItems: "center" },
  deviceIcon: { width: 44, height: 44, borderRadius: 14, backgroundColor: "#252D23", alignItems: "center", justifyContent: "center" }, deviceInfo: { flex: 1, marginLeft: 13 },
  overline: { color: colors.muted, fontSize: 8, fontWeight: "800", letterSpacing: 1.4 }, deviceName: { color: colors.text, fontSize: 14, fontWeight: "700", marginTop: 3 },
  deviceMeta: { color: colors.muted, fontSize: 10, marginTop: 3 }, signal: { width: 10, height: 10, borderRadius: 5, backgroundColor: colors.line }, signalOn: { backgroundColor: "#263B26" },
  signalDot: { width: 4, height: 4, borderRadius: 2, backgroundColor: colors.muted, alignSelf: "center", marginTop: 3 }, signalDotOn: { backgroundColor: colors.lime },
  pages: { marginTop: 18, flexGrow: 0 }, pagesContent: { alignItems: "center", gap: 8 },
  pageChip: { borderWidth: 1, borderColor: colors.line, borderRadius: 20, paddingVertical: 9, paddingHorizontal: 14, backgroundColor: colors.panel },
  pageChipActive: { backgroundColor: colors.lime, borderColor: colors.lime }, pageText: { color: colors.muted, fontSize: 9, fontWeight: "800", letterSpacing: 1 }, pageTextActive: { color: colors.bg },
  addPage: { width: 34, height: 34, borderWidth: 1, borderColor: colors.line, borderRadius: 17, alignItems: "center", justifyContent: "center" },
  pageHint: { color: colors.muted, fontSize: 10, marginTop: 9, marginLeft: 3 },
  newPage: { flexDirection: "row", alignItems: "center", gap: 8, marginTop: 11 },
  pageInput: { flex: 1, height: 42, backgroundColor: colors.panel, borderColor: colors.line, borderWidth: 1, borderRadius: 12, color: colors.text, paddingHorizontal: 12, fontSize: 12 },
  pageSave: { height: 42, borderRadius: 12, backgroundColor: colors.lime, paddingHorizontal: 14, alignItems: "center", justifyContent: "center" }, deletePage: { height: 42, width: 42, borderRadius: 12, backgroundColor: colors.panel, borderColor: colors.line, borderWidth: 1, alignItems: "center", justifyContent: "center" }, cancelPage: { height: 42, width: 34, alignItems: "center", justifyContent: "center" }, pageSaveText: { color: colors.bg, fontSize: 9, fontWeight: "900", letterSpacing: 1 },
  sectionHeading: { marginTop: 26, marginBottom: 14, flexDirection: "row", justifyContent: "space-between", alignItems: "center" }, sectionTitle: { color: colors.text, fontSize: 18, fontWeight: "700" },
  sectionSub: { color: colors.muted, fontSize: 11, marginTop: 4 }, addText: { color: colors.lime, fontSize: 11, fontWeight: "800", letterSpacing: 1 },
  empty: { minHeight: 350, padding: 25, borderWidth: 1, borderStyle: "dashed", borderColor: "#343D3E", borderRadius: radius.lg, alignItems: "center", justifyContent: "center", backgroundColor: "#0E1214" },
  orbit: { width: 74, height: 74, borderWidth: 1, borderColor: "#343D3E", borderRadius: 37, alignItems: "center", justifyContent: "center", marginBottom: 22 }, orbitInner: { width: 52, height: 52, borderRadius: 26, backgroundColor: "#252D23", alignItems: "center", justifyContent: "center" },
  emptyTitle: { color: colors.text, fontSize: 20, fontWeight: "700", letterSpacing: -0.5 }, emptyCopy: { color: colors.muted, textAlign: "center", lineHeight: 20, fontSize: 13, marginTop: 9, maxWidth: 260 },
  primary: { height: 50, paddingHorizontal: 18, borderRadius: 25, backgroundColor: colors.lime, flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 10, marginTop: 22 }, primaryText: { color: colors.bg, fontSize: 10, fontWeight: "900", letterSpacing: 1 },
  featureRow: { flexDirection: "row", alignItems: "center", gap: 7, marginTop: 23 }, featureText: { color: colors.muted, fontSize: 10 }, footnote: { color: colors.muted, fontSize: 11, textAlign: "center", margin: 18 }
});
