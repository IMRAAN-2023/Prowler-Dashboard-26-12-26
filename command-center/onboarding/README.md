# Client onboarding (read-only access)

Shellkode reads each client's security posture, cost, inventory, and audit data through a read-only
IAM role that the client creates in their own AWS account. Shellkode never receives access keys,
and the role cannot change anything in the account.

## What the client deploys

`shellkode-readonly-role.yaml` creates one IAM role, `ShellkodeReadOnly`. It trusts only the
Shellkode hub account and requires an external ID that Shellkode generates per client.

Attached AWS managed policies (all read-only):
- `SecurityAudit`
- `ViewOnlyAccess`
- `AWSSecurityHubReadOnlyAccess`
- `AmazonInspector2ReadOnlyAccess`
- `AmazonGuardDutyReadOnlyAccess`
- `AWSBillingReadOnlyAccess`

## Steps

1. Shellkode generates a unique external ID for the client and gives it to the client privately.
2. The client's admin deploys the template in each account to be measured:

   ```powershell
   aws cloudformation deploy `
     --template-file shellkode-readonly-role.yaml `
     --stack-name shellkode-readonly `
     --parameter-overrides ExternalId=<external-id-from-shellkode> `
     --capabilities CAPABILITY_NAMED_IAM `
     --region <home-region>
   ```

3. The client sends back the `RoleArn` output of the stack. Only the ARN goes back, never keys.
4. Shellkode runs the collector for that client:

   ```powershell
   $env:SHELLKODE_EXTERNAL_ID = "<external-id>"
   .\collector\Collect-ClientData.ps1 -ClientId <client-id> -RoleArn <role-arn> -Regions <regions>
   ```

## Organizations (multiple child accounts)

If the client uses an AWS Organization, deploy the same template to every child account with a
StackSet from the management account. Use the same external ID for the whole client, and deploy to
the OU or account list you choose. The collector then runs once per child account, using that
account's role ARN.

## Revoking access

The client deletes the stack (`aws cloudformation delete-stack --stack-name shellkode-readonly`).
That removes the role, and Shellkode loses access immediately.
