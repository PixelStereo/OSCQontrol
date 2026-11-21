export type Parameter = { address: string; name: string; type: string; value?: unknown };

function labelFor(address: string, node: any) {
  return String(node?.DESCRIPTION || node?.name || address.split("/").filter(Boolean).pop() || address);
}

export function flattenOscQuery(root: any): Parameter[] {
  const found: Parameter[] = [];
  const visit = (node: any, fallback: string) => {
    if (!node || typeof node !== "object") return;
    const address = String(node.FULL_PATH || fallback || "/");
    const type = String(node.TYPE || "");
    if (type && !node.CONTENTS) found.push({ address, name: labelFor(address, node), type, value: node.VALUE });
    const children = node.CONTENTS;
    if (children && typeof children === "object") {
      Object.entries(children).forEach(([key, child]) => {
        const path = address === "/" ? "/" + key : address + "/" + key;
        visit(child, path);
      });
    }
  };
  visit(root, "/");
  return found;
}

export async function loadNamespace(host: string, port: number): Promise<Parameter[]> {
  const response = await fetch("http://" + host + ":" + port + "/?OSCQUERY", {
    headers: { Accept: "application/json" }
  });
  if (!response.ok) throw new Error("The device returned HTTP " + response.status);
  return flattenOscQuery(await response.json());
}
