import { Buffer } from "buffer";
import OscTransport from "../modules/osc-transport";

function oscString(value: string) {
  const raw = Buffer.from(value + String.fromCharCode(0), "utf8");
  const padded = Math.ceil(raw.length / 4) * 4;
  const out = Buffer.alloc(padded);
  raw.copy(out);
  return out;
}
function packet(address: string, value: number, kind: "fader" | "toggle" | "trigger", oscType: string) {
  const numeric = kind !== "toggle";
  const tag = numeric ? (oscType === "i" ? ",i" : ",f") : value > 0 ? ",T" : ",F";
  const head = oscString(address);
  const type = oscString(tag);
  if (!numeric) return Buffer.concat([head, type]);
  const body = Buffer.alloc(4);
  if (oscType === "i") body.writeInt32BE(Math.round(value), 0);
  else body.writeFloatBE(value, 0);
  return Buffer.concat([head, type, body]);
}
export function decodeOsc(data: ArrayBuffer): { address: string; value: number | boolean } | undefined {
  try {
    const bytes = Buffer.from(data);
    const readString = (start: number) => {
      let end = start;
      while (end < bytes.length && bytes[end] !== 0) end++;
      const value = bytes.toString("utf8", start, end);
      return { value, next: Math.ceil((end + 1) / 4) * 4 };
    };
    if (bytes.toString("utf8", 0, 8) === "#bundle\0") return undefined;
    const address = readString(0);
    const tags = readString(address.next);
    const tag = tags.value.slice(1, 2);
    if (tag === "T") return { address: address.value, value: true };
    if (tag === "F") return { address: address.value, value: false };
    if (tag === "f" && tags.next + 4 <= bytes.length) return { address: address.value, value: bytes.readFloatBE(tags.next) };
    if (tag === "i" && tags.next + 4 <= bytes.length) return { address: address.value, value: bytes.readInt32BE(tags.next) };
  } catch {}
  return undefined;
}
export function sendOsc(host: string, port: number, address: string, value: number, kind: "fader" | "toggle" | "trigger", oscType = "f") {
  try {
    const data = packet(address, value, kind, oscType);
    OscTransport.send(host, port, Array.from(data)).catch((error) => console.warn("OSC send failed", error));
  } catch (error) { console.warn("OSC transport unavailable", error); }
}
