import { Ionicons } from "@expo/vector-icons";
import { Tabs } from "expo-router";
import React from "react";
import { colors } from "../../src/theme";

export default function TabLayout() {
  return (
    <Tabs screenOptions={{
      headerShown: false,
      tabBarStyle: { backgroundColor: colors.bg, borderTopColor: colors.line, height: 84, paddingTop: 10, paddingBottom: 24 },
      tabBarActiveTintColor: colors.lime,
      tabBarInactiveTintColor: colors.muted,
      tabBarLabelStyle: { fontSize: 10, letterSpacing: 1, fontWeight: "700" }
    }}>
      <Tabs.Screen name="index" options={{ title: "SURFACE", tabBarIcon: ({ color, size }) => <Ionicons name="grid" size={size} color={color} /> }} />
      <Tabs.Screen name="devices" options={{ title: "DEVICES", tabBarIcon: ({ color, size }) => <Ionicons name="radio" size={size} color={color} /> }} />
      <Tabs.Screen name="settings" options={{ title: "SETTINGS", tabBarIcon: ({ color, size }) => <Ionicons name="options" size={size} color={color} /> }} />
    </Tabs>
  );
}
