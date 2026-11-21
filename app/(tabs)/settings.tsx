import { Ionicons } from "@expo/vector-icons";
import React from "react";
import { ScrollView, StyleSheet, Text, View } from "react-native";
import { colors, radius } from "../../src/theme";

function Row({ icon, title, detail }: { icon: any; title: string; detail: string }) {
  return <View style={styles.row}><View style={styles.icon}><Ionicons name={icon} size={17} color={colors.lime} /></View><View style={{ flex: 1 }}><Text style={styles.rowTitle}>{title}</Text><Text style={styles.detail}>{detail}</Text></View><Ionicons name="chevron-forward" size={15} color={colors.muted} /></View>;
}
export default function SettingsScreen() {
  return (
    <ScrollView style={styles.root} contentContainerStyle={styles.content}>
      <Text style={styles.kicker}>PREFERENCES</Text><Text style={styles.title}>Settings</Text>
      <View style={styles.card}>
        <Row icon="wifi-outline" title="Local network" detail="Discovery and control stay on your Wi-Fi." />
        <View style={styles.separator} />
        <Row icon="radio-outline" title="OSC transport" detail="OSC messages are sent over UDP." />
        <View style={styles.separator} />
        <Row icon="phone-portrait-outline" title="Haptics" detail="Tactile feedback for switches and triggers." />
      </View>
      <View style={styles.about}><Text style={styles.aboutTitle}>KADRAN</Text><Text style={styles.aboutVersion}>MOBILE · EARLY ACCESS · 0.1.0</Text><Text style={styles.aboutCopy}>A pocket control surface for the gear you already own.</Text></View>
    </ScrollView>
  );
}
const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.bg }, content: { padding: 22, paddingTop: 64 },
  kicker: { color: colors.lime, fontSize: 9, fontWeight: "800", letterSpacing: 1.8 },
  title: { color: colors.text, fontSize: 32, fontWeight: "800", letterSpacing: -1.5, marginTop: 6, marginBottom: 25 },
  card: { backgroundColor: colors.panel, borderColor: colors.line, borderWidth: 1, borderRadius: radius.md, paddingHorizontal: 15 },
  row: { minHeight: 76, flexDirection: "row", alignItems: "center", gap: 13 },
  icon: { width: 38, height: 38, borderRadius: 13, backgroundColor: colors.panelRaised, alignItems: "center", justifyContent: "center" },
  rowTitle: { color: colors.text, fontSize: 13, fontWeight: "700" },
  detail: { color: colors.muted, fontSize: 10, marginTop: 4 },
  separator: { height: 1, backgroundColor: colors.line },
  about: { marginTop: 24, backgroundColor: colors.panel, borderRadius: radius.md, padding: 20 },
  aboutTitle: { color: colors.text, fontSize: 14, fontWeight: "900", letterSpacing: 2 },
  aboutVersion: { color: colors.lime, fontSize: 8, fontWeight: "800", letterSpacing: 1.2, marginTop: 6 },
  aboutCopy: { color: colors.muted, fontSize: 12, marginTop: 17 }
});
