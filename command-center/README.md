# Command center (multi-client AWS security reporting)

Static report site for security posture, cost, inventory, audit findings, and service descriptions,
with a client portfolio view. Pages read a data file (`site/data.js`) that the build script writes.

## Folders

- `site/`: pages (`login`, `portfolio`, `index`, `security`, `cost`, `inventory`, `audit`, `services`) and shared assets.
- `build/`: `Build-Dashboard.ps1` reads AWS (read-only) and writes `site/data.js`. `Publish-Dashboard.ps1` runs the build and uploads `site/` to an S3 bucket.
- `onboarding/`: `shellkode-readonly-role.yaml` creates a read-only role in a client account, and the onboarding guide.
- `collector/`: `Collect-ClientData.ps1` assumes a client's role with an external ID and writes a snapshot.
- `clients/registry.example.json`: format of the client registry. Keep your real registry out of the repository.

## Placeholders

Replace these before use:
- `<hub-account-id>`: your AWS account ID (onboarding template and the template default)
- `<your-site-bucket>`: pass as the `-Bucket` parameter of `Publish-Dashboard.ps1`
- Logo: add your own `site/assets/shellkode-logo.png`

## Security

- Never commit `site/data.js`, `clients-data/`, scan output, or real client registries. They contain account and resource IDs.
- Serve the site behind an access gate. The pages assume a login in front of them.
