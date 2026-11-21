export type Parameter = { address: string; name: string; type: string; value?: unknown; min: number; max: number; access: number; choices: string[] };
export type NamespaceResult = { name: string; oscPort: number; wsPort: number; supportsListen: boolean; parameters: Parameter[] };

function labelFor(address: string, node: any) {
  return String(node?.DESCRIPTION || node?.name || address.split("/").filter(Boolean).pop() || address);
}
export function flattenOscQuery(root: any): Parameter[] {
  const found: Parameter[] = [];
  const visit = (node: any, fallback: string) => {
    if (!node || typeof node !== "object") return;
    const address = String(node.FULL_PATH || fallback || "/");
    const type = String(node.TYPE || "");
    const access = Number(node.ACCESS ?? 3);
    const range = Array.isArray(node.RANGE) ? node.RANGE[0] : node.RANGE;
    const value = Array.isArray(node.VALUE) ? node.VALUE[0] : node.VALUE;
    const choices = Array.isArray(range?.VALS) ? range.VALS.map(String) : [];
    const scalar = type === "f" || type === "i" || type === "T" || type === "F";
    const choice = type === "s" && choices.length > 0;
    if ((scalar || choice) && !node.CONTENTS && (access & 2) !== 0) {
      const min = choice ? 0 : Number(range?.MIN ?? 0);
      const rawMax = choice ? choices.length - 1 : Number(range?.MAX ?? 1);
      const max = Number.isFinite(rawMax) && rawMax > min ? rawMax : min + 1;
      found.push({ address, name: labelFor(address, node), type, value, min, max, access, choices });
    }
    if (node.CONTENTS && typeof node.CONTENTS === "object") {
      Object.entries(node.CONTENTS).forEach(([key, child]) => visit(child, address === "/" ? "/" + key : address + "/" + key));
    }
  };
  visit(root, "/");
  return found;
}
async function getJson(url: string) {
  const response = await fetch(url, { headers: { Accept: "application/json" } });
  if (!response.ok) throw new Error("The device returned HTTP " + response.status);
  return response.json();
}
export async function loadNamespace(host: string, httpPort: number): Promise<NamespaceResult> {
  const base = "http://" + host + ":" + httpPort;
  const info = await getJson(base + "/?HOST_INFO");
  const root = await getJson(base + "/");
  return {
    name: String(info.NAME || ""),
    oscPort: Number(info.OSC_PORT) || httpPort,
    wsPort: Number(info.WS_PORT) || httpPort,
    supportsListen: Boolean(info.EXTENSIONS?.LISTEN),
    parameters: flattenOscQuery(root)
  };
}
export async function loadValue(host: string, httpPort: number, address: string): Promise<unknown> {
  const encodedPath = encodeURIComponent(address).replace(/%2F/gi, "/");
  const result = await getJson("http://" + host + ":" + httpPort + encodedPath + "?VALUE");
  return Array.isArray(result.VALUE) ? result.VALUE[0] : result.VALUE;
}
