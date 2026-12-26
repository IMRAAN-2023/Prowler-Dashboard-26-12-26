# Security Audit Findings page

A static page that lists every failing Prowler check for an AWS account, with the risk,
remediation steps, and the cost and infrastructure impact of each fix.

The converter reuses `server/reports/csvParser.js` and its remediation knowledge base, so the
page shows the same findings and remediation text as the Prowler Hub reports.

## 1. Scan the account (read-only)

Use a profile with read-only access, such as `ReadOnlyAccess` or `SecurityAudit` plus
`ViewOnlyAccess`:

```powershell
$env:PYTHONUTF8 = "1"   # avoids a Windows encoding crash when Prowler writes its report
prowler aws --profile <read-only-profile> --region <region> --output-formats csv --output-directory <scan-folder>
```

Keep the scan folder outside this repository. Scan output contains account and resource IDs.

## 2. Convert the report

```powershell
node audit-page/build-audit-data.mjs <scan-folder>\prowler-output-<account>-<timestamp>.csv
```

This writes `audit-page/output/audit-data.js`. The output folder is ignored by Git.

## 3. View the page

Copy `audit-page/site/audit.html` and `audit-page/site/assets/` into your site, next to the
generated `audit-data.js`, then open `audit.html`. The page expects the data file at the site root.

## Notes

- The page shows the account ID masked, but the data file contains full resource IDs. Serve it
  only behind access control.
- Re-run the converter after each scan. Results reflect the time of the scan.
