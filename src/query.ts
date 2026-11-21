export type Parameter = { address: string; name: string; type: string; value?: unknown; min: number; max: number };
function labelFor(address: string, node: any) {
  return String(node?.DESCRIPTION || node?.name || address.split("/").filter(Boolean).pop() || address);
}
export function flattenOscQuery(root: any): Parameter[] {
  const found: Parameter[] = [];
  const visit = (node: any, fallback: string) => {
    if (!node || typeof node !== "object") return;
    const address = String(node.FULL_PATH || fallback || "/");
    const type = String(node.TYPE || "");
    if ((type === "f" || type === "i" || type === "T" || type === "F") && !node.CONTENTS) {
      const range = node.RANGE || {};
      const min = Number(range.MIN ?? 0);
      const max = Number(range.MAX ?? 1);
      found.push({ address, name: labelFor(address, node), type, value: node.VALUE, min, max: Number.isFinite(max) && max > min ? max : min + 1 });
    }
    if (node.CONTENTS && typeof node.CONTENTS === "object") {
      Object.entries(node.CONTENTS).forEach(([key, child]) => {
        visit(child, address === "/" ? "/" + key : address + "/" + key);
      });
    }
  };
  visit(root, "/");
  return found;
}
export async function loadNamespace(host: string, port: number): Promise<Parameter[]> {
  const response = await fetch("http://" + host + ":" + port + "/?OSCQUERY", { headers: { Accept: "application/json" } });
  if (!response.ok) throw new Error("The device returned HTTP " + response.status);
  return flattenOscQuery(await response.json());
}
