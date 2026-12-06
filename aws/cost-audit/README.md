# aws-cost-audit

**Purpose:** Inventory every AWS resource that can cost money across all enabled regions,
and surface customer-managed KMS keys you may be paying for but no longer need.

## What it does

Scans all enabled regions (in parallel) and lists resources that typically drive a bill:

- **KMS customer-managed keys** — the main focus. Each is billed ~USD 1/month even while
  disabled. For every active (not pending-deletion) key, the script prints a ready-to-run
  `aws kms schedule-key-deletion` command at the end — **printed only, never executed.**
- **Compute / network:** EC2 instances, EBS volumes, EBS snapshots, self-owned AMIs,
  Elastic IPs, NAT gateways, interface/GWLB VPC endpoints, ALB/NLB/GWLB and classic load
  balancers, EKS clusters, Lambda functions.
- **Databases / storage / secrets:** RDS instances, RDS/Aurora clusters, manual RDS
  snapshots, DynamoDB tables, ECR repositories, Secrets Manager secrets.
- **Logging / monitoring:** CloudWatch log groups, CloudWatch alarms, CloudTrail trails.
- **S3 (global):** each bucket's region, object count/size, encryption and versioning.
- **Cost Explorer (optional):** last month's cost grouped by usage type, with `--with-cost-explorer`.

Where relevant, the KMS key id is shown alongside the resource (EBS, RDS, Lambda, logs,
ECR, secrets, CloudTrail, S3), so you can tell which keys are in use before deleting any.

## Read-only or changes things?

**Read-only.** The script never creates, modifies or deletes anything. The suggested KMS
cleanup is *printed* for you to review and run yourself. It is not gated behind `--apply`
because there is nothing to apply.

> The only call that incurs a charge is `--with-cost-explorer`: each Cost Explorer API
> request is billed USD 0.01. It is off by default.

## Prerequisites

- **AWS CLI v2.**
- **Bash 3.2+** (works with the bash shipped on macOS).
- Read access to the account. The managed **`ReadOnlyAccess`** policy is enough.
  If you prefer a scoped policy, the exact actions used are:

  ```
  sts:GetCallerIdentity
  ec2:DescribeRegions, ec2:DescribeInstances, ec2:DescribeVolumes,
  ec2:DescribeSnapshots, ec2:DescribeImages, ec2:DescribeAddresses,
  ec2:DescribeNatGateways, ec2:DescribeVpcEndpoints
  kms:ListKeys, kms:DescribeKey, kms:ListAliases, kms:GetKeyRotationStatus
  elasticloadbalancing:DescribeLoadBalancers
  eks:ListClusters
  lambda:ListFunctions
  rds:DescribeDBInstances, rds:DescribeDBClusters, rds:DescribeDBSnapshots
  dynamodb:ListTables
  ecr:DescribeRepositories
  secretsmanager:ListSecrets
  logs:DescribeLogGroups
  cloudwatch:DescribeAlarms
  cloudtrail:DescribeTrails
  s3:ListAllMyBuckets, s3:GetBucketLocation, s3:GetEncryptionConfiguration,
  s3:GetBucketVersioning, s3:ListBucket
  ce:GetCostAndUsage          # only with --with-cost-explorer
  ```

Missing permissions on any single call are ignored silently (that section is just omitted),
except credentials and `ec2:DescribeRegions`, which are required to start.

## Usage

```
./aws-cost-audit.sh - READ-ONLY inventory of AWS resources that can cost money,
across every region enabled on the account.

Nothing is created, modified or deleted. Clean-up commands are only PRINTED
at the end, for you to review and run yourself.

Usage:
  ./aws-cost-audit.sh                       # default AWS CLI profile
  ./aws-cost-audit.sh --profile perso       # named profile
  ./aws-cost-audit.sh --with-cost-explorer  # also show last month's cost by usage type
                                            # (each Cost Explorer API call is billed USD 0.01)
```

Run time is typically 1–3 minutes, depending on how many regions are enabled.

## Sample output

```
AWS cost audit - account 123456789012 - 2026-12-06 10:42
Scanning regions: eu-west-1 us-east-1 us-west-2

== eu-west-1 ==
  KMS customer managed keys (USD 1/month each, even disabled; not billed once pending deletion)
      1234abcd-12ab-34cd-56ef-1234567890ab  state=Enabled  created=2023-02-11  alias=alias/old-app  rotation=true  desc=-
      abcd1234-ab12-cd34-ef56-0987654321ba  state=Disabled  created=2022-08-01  alias=-  rotation=n/a  desc=legacy
  EBS volumes [id, GiB, type, state, encrypted, kms key]
      vol-0a1b2c3d4e5f6a7b8  50  gp3  available  True  arn:aws:kms:eu-west-1:123456789012:key/1234abcd-...
  Elastic IPs (public IPv4 is billed hourly)
      203.0.113.25  eipalloc-0abc123  None

== S3 buckets (global) ==
      my-bucket  region=eu-west-1  128 objects, 42.3 MiB  encryption=aws:kms arn:...  versioning=Enabled

== Suggested KMS clean-up (NOT executed - review first) ==
  WARNING: once the waiting period ends, deletion is permanent and anything encrypted
  with the key (S3 objects, EBS volumes, secrets, log groups, Terraform state...)
  becomes unreadable. Check the "kms key" columns above first.
  Scheduling deletion stops the monthly fee right away; undo it during the waiting
  period with:  aws kms cancel-key-deletion --region <region> --key-id <id>

  aws kms schedule-key-deletion --region eu-west-1 --key-id abcd1234-... --pending-window-in-days 7   # no alias
```

> Account id, IPs, bucket names and key ids above are placeholders — redact your real
> values before sharing output.

## Limitations

- Lists resources; it does **not** compute per-resource dollar amounts. Use
  `--with-cost-explorer` for actual spend by usage type.
- Only inventories the resource types listed above — not an exhaustive audit of every
  billable AWS service.
- "Idle" is not detected automatically. The script surfaces resources; deciding what is
  safe to remove is on you — especially KMS keys, whose deletion is irreversible.
- Silently skips any call your role can't make, so a restrictive policy yields a partial
  report with no error.

## Changelog

- **v1.0** — Initial version: multi-region read-only inventory, KMS cleanup suggestions,
  S3 global summary, optional Cost Explorer breakdown.
