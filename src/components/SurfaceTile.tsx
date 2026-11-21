import { Ionicons } from "@expo/vector-icons";
import * as Haptics from "expo-haptics";
import React, { useMemo, useState } from "react";
import { Alert, PanResponder, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { sendOsc } from "../osc";
import { colors, radius } from "../theme";
import type { Device, SurfaceControl } from "../types";

export function SurfaceTile({ control, device, onValue, onRemove }: {
  control: SurfaceControl; device?: Device; onValue: (value: number) => void; onRemove: () => void;
}) {
  const [width, setWidth] = useState(1);
  const value = control.value;
  const pct = Math.max(0, Math.min(1, value));
  const update = (x: number) => {
    const next = Math.max(0, Math.min(1, x / Math.max(width, 1)));
    onValue(next);
    if (device) {
      const wireValue = control.min + next * (control.max - control.min);
      sendOsc(device.host, device.oscPort || device.port, control.address, wireValue, "fader", control.oscType);
    }
  };
  const pan = useMemo(() => PanResponder.create({
    onStartShouldSetPanResponder: () => control.kind === "fader",
    onMoveShouldSetPanResponder: () => control.kind === "fader",
    onPanResponderGrant: (event) => update(event.nativeEvent.locationX),
    onPanResponderMove: (event) => update(event.nativeEvent.locationX)
  }), [width, control.id, device?.id, device?.host, device?.port, device?.oscPort]);
  const toggle = () => {
    const next = value > 0 ? 0 : 1;
    onValue(next);
    if (device) sendOsc(device.host, device.oscPort || device.port, control.address, next, control.kind === "trigger" ? "trigger" : "toggle", control.oscType);
    Haptics.selectionAsync().catch(() => undefined);
  };
  const choose = (choice: string, index: number) => {
    onValue(index / Math.max(1, control.choices.length - 1));
    if (device) sendOsc(device.host, device.oscPort || device.port, control.address, choice, "choice", "s");
    Haptics.selectionAsync().catch(() => undefined);
  };
  const confirmRemove = () => Alert.alert("Remove control?", control.label + " will be removed from this page.", [
    { text: "Cancel", style: "cancel" }, { text: "Remove", style: "destructive", onPress: onRemove }
  ]);

  return (
    <View style={styles.card}>
      <View style={styles.top}>
        <View style={styles.labelWrap}>
          <Text style={styles.label} numberOfLines={1}>{control.label}</Text>
          <Text style={styles.address} numberOfLines={1}>{control.address} · {device?.name || "Device unavailable"}</Text>
        </View>
        <Pressable accessibilityLabel="Remove control" onPress={confirmRemove} hitSlop={10}><Ionicons name="ellipsis-horizontal" size={20} color={colors.muted} /></Pressable>
      </View>
      {control.kind === "fader" ? (
        <>
          <View style={styles.valueRow}><Text style={styles.value}>{Math.round(value * 100)}<Text style={styles.percent}>%</Text></Text><View style={styles.live}><View style={[styles.liveDot, device && styles.liveDotOn]} /><Text style={styles.liveText}>{device ? "READY" : "OFFLINE"}</Text></View></View>
          <View onLayout={(event) => setWidth(event.nativeEvent.layout.width)} style={styles.trackArea} {...pan.panHandlers}><View style={styles.track}><View style={[styles.fill, { width: (pct * 100) + "%" }]} /></View><View style={[styles.thumb, { left: Math.max(0, Math.min(width - 28, pct * width - 14)) }]} /></View>
          <View style={styles.range}><Text style={styles.rangeLabel}>{control.min}</Text><Text style={styles.rangeLabel}>{control.max}</Text></View>
        </>
      ) : control.kind === "choice" ? (
        <ScrollView horizontal showsHorizontalScrollIndicator={false} style={styles.choiceScroll} contentContainerStyle={styles.choices}>
          {control.choices.map((choice, index) => {
            const active = Math.round(value * Math.max(0, control.choices.length - 1)) === index;
            return <Pressable key={choice + index} onPress={() => choose(choice, index)} style={[styles.choice, active && styles.choiceActive]}><Text style={[styles.choiceText, active && styles.choiceTextActive]} numberOfLines={1}>{choice}</Text></Pressable>;
          })}
        </ScrollView>
      ) : (
        <Pressable onPress={toggle} style={[styles.action, value > 0 && styles.actionActive]}>
          <Ionicons name={control.kind === "trigger" ? "flash" : "power"} size={19} color={value > 0 ? colors.bg : colors.lime} />
          <Text style={[styles.actionText, value > 0 && styles.actionTextActive]}>{value > 0 ? "ACTIVE" : control.kind === "trigger" ? "TRIGGER" : "OFF"}</Text>
          <View style={[styles.toggle, value > 0 && styles.toggleActive]}><View style={[styles.knob, value > 0 && styles.knobActive]} /></View>
        </Pressable>
      )}
    </View>
  );
}
const styles = StyleSheet.create({
  card: { backgroundColor: colors.panel, borderColor: colors.line, borderWidth: 1, borderRadius: radius.md, padding: 18, marginBottom: 12 },
  top: { flexDirection: "row", justifyContent: "space-between", alignItems: "flex-start" }, labelWrap: { flex: 1, paddingRight: 12 },
  label: { color: colors.text, fontSize: 15, fontWeight: "700", letterSpacing: 0.2 }, address: { color: colors.muted, fontSize: 10, marginTop: 5, fontFamily: "monospace" },
  valueRow: { flexDirection: "row", alignItems: "flex-end", justifyContent: "space-between", marginTop: 22 },
  value: { color: colors.text, fontSize: 42, fontWeight: "700", letterSpacing: -2 }, percent: { color: colors.muted, fontSize: 20, letterSpacing: 0 },
  live: { flexDirection: "row", alignItems: "center", gap: 6, marginBottom: 8 }, liveDot: { width: 6, height: 6, borderRadius: 3, backgroundColor: colors.muted },
  liveDotOn: { backgroundColor: colors.lime }, liveText: { color: colors.muted, fontSize: 9, letterSpacing: 1.2, fontWeight: "800" },
  trackArea: { height: 36, justifyContent: "center", marginTop: 17 }, track: { height: 5, borderRadius: 4, backgroundColor: colors.line, overflow: "hidden" },
  fill: { height: "100%", backgroundColor: colors.lime, borderRadius: 4 }, thumb: { position: "absolute", top: 5, width: 28, height: 28, borderRadius: 14, backgroundColor: colors.lime, borderColor: colors.bg, borderWidth: 4 },
  range: { flexDirection: "row", justifyContent: "space-between" }, rangeLabel: { color: colors.muted, fontSize: 10 },
  choiceScroll: { marginTop: 18, flexGrow: 0 }, choices: { flexDirection: "row", gap: 8 },
  choice: { maxWidth: 132, borderWidth: 1, borderColor: colors.line, backgroundColor: colors.panelRaised, borderRadius: 14, paddingVertical: 12, paddingHorizontal: 14 },
  choiceActive: { backgroundColor: colors.lime, borderColor: colors.lime },
  choiceText: { color: colors.muted, fontSize: 11, fontWeight: "700" }, choiceTextActive: { color: colors.bg },
  action: { height: 62, borderRadius: 16, backgroundColor: colors.panelRaised, flexDirection: "row", alignItems: "center", paddingHorizontal: 15, gap: 10, marginTop: 18 },
  actionActive: { backgroundColor: colors.lime }, actionText: { color: colors.lime, fontWeight: "800", fontSize: 11, letterSpacing: 1.1, flex: 1 },
  actionTextActive: { color: colors.bg }, toggle: { width: 44, height: 26, borderRadius: 13, backgroundColor: colors.line, padding: 3, justifyContent: "center" },
  toggleActive: { backgroundColor: "rgba(9,11,13,0.18)" }, knob: { width: 20, height: 20, borderRadius: 10, backgroundColor: colors.muted }, knobActive: { alignSelf: "flex-end", backgroundColor: colors.bg }
});
