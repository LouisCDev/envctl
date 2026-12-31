# envctl

Temporary preview environments on AWS. Open a pull request and get a running copy of the app at its own URL. Close it, or wait for the time limit, and the copy is deleted.

## How it works

```mermaid
flowchart LR
  PR[Pull request] --> GH[GitHub Actions] -- OIDC --> SFN[Step Functions]
  CLI[envctl CLI] --> SFN
  SFN --> CFN[CloudFormation] --> ENV[Lambda + URL, role, log group]
  SFN -- after the TTL --> CFN
```

The Step Functions state machine is the orchestrator. It creates or updates a CloudFormation stack, waits for it to settle, sleeps until the time limit and deletes it. It calls CloudFormation through AWS SDK integrations, so there is no orchestration code to run or patch. Details are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Guardrails

- Every environment expires: 60 minutes by default, 240 at most, three environments at once (checked by the CLI).
- CloudFormation works through its own role, limited to names starting `envctl-env-`.
- Roles it creates must carry a permissions boundary that allows writing logs and nothing else.
- GitHub assumes a role by OIDC that can only start, stop and read runs. Pull requests from forks are skipped.

## Deploy

Needs Terraform 1.10+, Node 22+, AWS credentials and the GitHub CLI.

```sh
npm ci && npm test
cp terraform/terraform.tfvars.example terraform/terraform.tfvars   # set your repository
terraform -chdir=terraform init
terraform -chdir=terraform apply
```

Then point the CLI and the repository at the outputs:

```sh
export ENVCTL_STATE_MACHINE_ARN=$(terraform -chdir=terraform output -raw state_machine_arn)
export ENVCTL_BOUNDARY_ARN=$(terraform -chdir=terraform output -raw boundary_arn)
gh variable set STATE_MACHINE_ARN --body "$ENVCTL_STATE_MACHINE_ARN"
gh variable set BOUNDARY_ARN --body "$ENVCTL_BOUNDARY_ARN"
gh variable set AWS_ROLE_ARN --body "$(terraform -chdir=terraform output -raw github_role_arn)"
gh variable set AWS_REGION --body us-east-2
```

## Use

```sh
node src/cli.mjs up demo 15   # create, prints the URL
node src/cli.mjs list
node src/cli.mjs down demo
```

## Cost

Step Functions Standard includes 4,000 state transitions a month free, and a typical environment uses a few dozen. CloudFormation is free for AWS resources. Preview Lambdas and their logs sit well inside the free allowances at demo traffic. Nothing is billed by the hour.

## Limits

- The previewed app is one Lambda function of at most 4,096 bytes (the CloudFormation parameter limit). Larger apps would need the code uploaded to S3.
- Preview URLs are public while they exist. Do not preview anything private.
- Remove with `down` for each environment first, then `terraform destroy`.
