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
export function sendOsc(host: string, port: number, address: string, value: number, kind: "fader" | "toggle" | "trigger", oscType = "f") {
  try {
    const data = packet(address, value, kind, oscType);
    OscTransport.send(host, port, Array.from(data)).catch((error) => console.warn("OSC send failed", error));
  } catch (error) { console.warn("OSC transport unavailable", error); }
}
