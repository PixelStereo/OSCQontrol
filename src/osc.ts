import { Buffer } from "buffer";
import OscTransport from "../modules/osc-transport";

function oscString(value: string) {
  const raw = Buffer.from(value + String.fromCharCode(0), "utf8");
  const padded = Math.ceil(raw.length / 4) * 4;
  const out = Buffer.alloc(padded);
  raw.copy(out);
  return out;
}
function packet(address: string, value: number | string, kind: "fader" | "toggle" | "trigger" | "choice", oscType: string) {
  const head = oscString(address);
  if (kind === "choice") return Buffer.concat([head, oscString(",s"), oscString(String(value))]);
  if (kind === "toggle") return Buffer.concat([head, oscString(Number(value) > 0 ? ",T" : ",F")]);
  const tag = oscType === "i" ? ",i" : ",f";
  const body = Buffer.alloc(4);
  if (oscType === "i") body.writeInt32BE(Math.round(Number(value)), 0);
  else body.writeFloatBE(Number(value), 0);
  return Buffer.concat([head, oscString(tag), body]);
}
export function decodeOsc(data: ArrayBuffer): { address: string; value: number | string | boolean } | undefined {
  try {
    const bytes = Buffer.from(data);
    const readString = (start: number) => {
      let end = start;
      while (end < bytes.length && bytes[end] !== 0) end++;
      return { value: bytes.toString("utf8", start, end), next: Math.ceil((end + 1) / 4) * 4 };
    };
    if (bytes.toString("utf8", 0, 8) === "#bundle\0") return undefined;
    const address = readString(0);
    const tags = readString(address.next);
    const tag = tags.value.slice(1, 2);
    if (tag === "T") return { address: address.value, value: true };
    if (tag === "F") return { address: address.value, value: false };
    if (tag === "s") return { address: address.value, value: readString(tags.next).value };
    if (tag === "f" && tags.next + 4 <= bytes.length) return { address: address.value, value: bytes.readFloatBE(tags.next) };
    if (tag === "i" && tags.next + 4 <= bytes.length) return { address: address.value, value: bytes.readInt32BE(tags.next) };
  } catch {}
  return undefined;
}
export function sendOsc(host: string, port: number, address: string, value: number | string, kind: "fader" | "toggle" | "trigger" | "choice", oscType = "f") {
  try {
    const data = packet(address, value, kind, oscType);
    OscTransport.send(host, port, Array.from(data)).catch((error) => console.warn("OSC send failed", error));
  } catch (error) { console.warn("OSC transport unavailable", error); }
}
