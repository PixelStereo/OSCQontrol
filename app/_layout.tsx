import { Stack } from "expo-router";
import { StatusBar } from "expo-status-bar";
import React from "react";
import { StoreProvider } from "../src/store";
import { colors } from "../src/theme";

export default function RootLayout() {
  return (
    <StoreProvider>
      <StatusBar style="light" />
      <Stack screenOptions={{ headerShown: false, contentStyle: { backgroundColor: colors.bg } }}>
        <Stack.Screen name="(tabs)" />
        <Stack.Screen name="device/[id]" options={{ presentation: "card", animation: "slide_from_right" }} />
      </Stack>
    </StoreProvider>
  );
}
