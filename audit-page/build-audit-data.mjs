// Converts a Prowler CSV into a data file for the Security Audit page.
// Reuses the parser in server/reports/csvParser.js, so findings and remediation text
// match the Prowler Hub reports.
//
// Usage: node audit-page/build-audit-data.mjs <prowler-output.csv> [output-file]
import { readFile, writeFile, mkdir } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseProwlerCsv } from "../server/reports/csvParser.js";

const here = path.dirname(fileURLToPath(import.meta.url));
const [, , input, outputArg] = process.argv;

if (!input) {
  console.error("Usage: node audit-page/build-audit-data.mjs <prowler-output.csv> [output-file]");
  process.exit(1);
}

const output = outputArg || path.join(here, "output", "audit-data.js");
const SEVERITY_RANK = { CRITICAL: 0, HIGH: 1, MEDIUM: 2, LOW: 3 };

const buffer = await readFile(input);
const result = parseProwlerCsv(buffer);

const findings = result.findings
  .map((f) => ({
    severity: f.severity,
    service: f.service_name,
    title: f.check_title,
    resource: f.resource_name || f.resource_uid,
    resourceId: f.resource_uid,
    region: f.region,
    risk: f.risk,
    remediation: f.remediation_text,
    costImpact: f.cost_impact,
    infraImpact: f.infra_impact,
  }))
  .sort(
    (a, b) =>
      SEVERITY_RANK[a.severity] - SEVERITY_RANK[b.severity] ||
      a.service.localeCompare(b.service) ||
      a.title.localeCompare(b.title)
  )
  .map((f, i) => ({ id: `F${String(i + 1).padStart(4, "0")}`, ...f }));

const payload = {
  generatedAt: new Date().toISOString(),
  accountId: result.detectedAccountId || "",
  regions: result.regions,
  passedCount: result.passedCount,
  findings,
};

await mkdir(path.dirname(output), { recursive: true });
await writeFile(output, `window.AUDIT = ${JSON.stringify(payload).replace(/<\//g, "<\\/")};\n`, "utf8");
console.log(`Wrote ${findings.length} failing checks (${result.passedCount} passed) to ${output}`);
