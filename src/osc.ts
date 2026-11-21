import dgram from "react-native-udp";
import { Buffer } from "buffer";
import type { Device } from "./types";

let socket: ReturnType<typeof dgram.createSocket> | undefined;

function oscString(value: string) {
  const raw = Buffer.from(value + String.fromCharCode(0), "utf8");
  const padded = Math.ceil(raw.length / 4) * 4;
  const out = Buffer.alloc(padded);
  raw.copy(out);
  return out;
}

function packet(address: string, value: number, kind: "fader" | "toggle" | "trigger") {
  const tag = kind === "fader" ? ",f" : value > 0 ? ",T" : ",F";
  const head = oscString(address);
  const type = oscString(tag);
  if (kind !== "fader") return Buffer.concat([head, type]);
  const body = Buffer.alloc(4);
  body.writeFloatBE(value, 0);
  return Buffer.concat([head, type, body]);
}

export function sendOsc(device: Device, address: string, value: number, kind: "fader" | "toggle" | "trigger") {
  try {
    if (!socket) {
      socket = dgram.createSocket("udp4");
      socket.bind(0);
    }
    const data = packet(address, value, kind);
    socket.send(data, 0, data.length, device.port, device.host, (error) => {
      if (error) console.warn("OSC send failed", error.message);
    });
  } catch (error) {
    console.warn("OSC transport unavailable", error);
  }
}
