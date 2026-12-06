#!/usr/bin/env bash
#
# aws-cost-audit.sh - READ-ONLY inventory of AWS resources that can cost money,
# across every region enabled on the account.
#
# Nothing is created, modified or deleted. Clean-up commands are only PRINTED
# at the end, for you to review and run yourself.
#
# Usage:
#   ./aws-cost-audit.sh                       # default AWS CLI profile
#   ./aws-cost-audit.sh --profile perso       # named profile
#   ./aws-cost-audit.sh --with-cost-explorer  # also show last month's cost by usage type
#                                             # (each Cost Explorer API call is billed USD 0.01)
#
# Requires: AWS CLI v2 and read access (e.g. the ReadOnlyAccess managed policy).
# Compatible with the bash 3.2 shipped on macOS. Takes 1-3 minutes.

set -uo pipefail

WITH_CE=false
while [ $# -gt 0 ]; do
  case "$1" in
    --profile) export AWS_PROFILE="${2:?--profile needs a name}"; shift 2 ;;
    --with-cost-explorer) WITH_CE=true; shift ;;
    -h|--help) sed -n '3,16p' "$0"; exit 0 ;;
    *) echo "Unknown argument: $1 (try --help)" >&2; exit 1 ;;
  esac
done

export AWS_PAGER=""

# Run an AWS CLI call in text mode. Prints nothing on error or empty/None result.
q() {
  local out
  out=$(aws --output text "$@" 2>/dev/null) || return 0
  if [ -z "$out" ] || [ "$out" = "None" ]; then return 0; fi
  printf '%s\n' "$out"
}

# Print a titled block only when it has content.
block() {
  [ -n "$2" ] || return 0
  printf '  %s\n' "$1"
  printf '%s\n' "$2" | sed 's/^/      /'
}

ACCOUNT=$(aws sts get-caller-identity --query Account --output text 2>/dev/null) || {
  echo "Cannot reach AWS: check your credentials (aws configure / aws sso login)." >&2
  exit 1
}
REGIONS=$(aws ec2 describe-regions --region us-east-1 --query 'Regions[].RegionName' --output text 2>/dev/null) || {
  echo "Cannot list regions (ec2:DescribeRegions denied?)." >&2
  exit 1
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

audit_region() {
  local r="$1" fix="$TMP/$1.fix"
  local keys k meta manager state created desc aliases rot kms_lines=""

  # --- KMS customer managed keys: billed monthly even when disabled -------------
  keys=$(q kms list-keys --region "$r" --query 'Keys[].KeyId')
  for k in $keys; do
    meta=$(q kms describe-key --region "$r" --key-id "$k" \
      --query 'KeyMetadata.[KeyManager,KeyState,CreationDate,Description]')
    IFS=$'\t' read -r manager state created desc <<< "$meta"
    [ "${manager:-}" = "CUSTOMER" ] || continue
    aliases=$(q kms list-aliases --region "$r" --key-id "$k" --query 'Aliases[].AliasName' | tr '\t' ',')
    rot=$(q kms get-key-rotation-status --region "$r" --key-id "$k" --query 'KeyRotationEnabled')
    kms_lines+="$k  state=$state  created=${created%%T*}  alias=${aliases:--}  rotation=${rot:-n/a}  desc=${desc:--}"$'\n'
    case "$state" in
      PendingDeletion|PendingReplicaDeletion) ;;
      *) echo "aws kms schedule-key-deletion --region $r --key-id $k --pending-window-in-days 7   # ${aliases:-no alias}" >> "$fix" ;;
    esac
  done
  block "KMS customer managed keys (USD 1/month each, even disabled; not billed once pending deletion)" "${kms_lines%$'\n'}"

  # --- Compute / network ----------------------------------------------------------
  block "EC2 instances (not terminated)" "$(q ec2 describe-instances --region "$r" \
    --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
    --query 'Reservations[].Instances[].[InstanceId,InstanceType,State.Name,Tags[?Key==`Name`]|[0].Value]')"
  block "EBS volumes [id, GiB, type, state, encrypted, kms key]" "$(q ec2 describe-volumes --region "$r" \
    --query 'Volumes[].[VolumeId,Size,VolumeType,State,Encrypted,KmsKeyId]')"
  block "EBS snapshots owned by you [id, GiB, date]" "$(q ec2 describe-snapshots --region "$r" --owner-ids self \
    --query 'Snapshots[].[SnapshotId,VolumeSize,StartTime,Description]')"
  block "AMIs owned by you" "$(q ec2 describe-images --region "$r" --owners self \
    --query 'Images[].[ImageId,Name,CreationDate]')"
  block "Elastic IPs (public IPv4 is billed hourly)" "$(q ec2 describe-addresses --region "$r" \
    --query 'Addresses[].[PublicIp,AllocationId,InstanceId]')"
  block "NAT gateways" "$(q ec2 describe-nat-gateways --region "$r" \
    --filter Name=state,Values=pending,available \
    --query 'NatGateways[].[NatGatewayId,VpcId,State]')"
  block "Interface VPC endpoints" "$(q ec2 describe-vpc-endpoints --region "$r" \
    --filters Name=vpc-endpoint-type,Values=Interface,GatewayLoadBalancer \
    --query 'VpcEndpoints[].[VpcEndpointId,ServiceName,State]')"
  block "Load balancers (ALB/NLB/GWLB)" "$(q elbv2 describe-load-balancers --region "$r" \
    --query 'LoadBalancers[].[LoadBalancerName,Type,State.Code]')"
  block "Classic load balancers" "$(q elb describe-load-balancers --region "$r" \
    --query 'LoadBalancerDescriptions[].[LoadBalancerName]')"
  block "EKS clusters" "$(q eks list-clusters --region "$r" --query 'clusters[]')"
  block "Lambda functions [name, runtime, kms key]" "$(q lambda list-functions --region "$r" \
    --query 'Functions[].[FunctionName,Runtime,KMSKeyArn]')"

  # --- Databases / storage / secrets ---------------------------------------------
  block "RDS instances [id, class, status, kms key]" "$(q rds describe-db-instances --region "$r" \
    --query 'DBInstances[].[DBInstanceIdentifier,DBInstanceClass,DBInstanceStatus,KmsKeyId]')"
  block "RDS/Aurora clusters" "$(q rds describe-db-clusters --region "$r" \
    --query 'DBClusters[].[DBClusterIdentifier,Engine,Status]')"
  block "RDS manual snapshots [id, GiB, date]" "$(q rds describe-db-snapshots --region "$r" --snapshot-type manual \
    --query 'DBSnapshots[].[DBSnapshotIdentifier,AllocatedStorage,SnapshotCreateTime]')"
  block "DynamoDB tables" "$(q dynamodb list-tables --region "$r" --query 'TableNames[]' | tr '\t' '\n')"
  block "ECR repositories [name, encryption, kms key]" "$(q ecr describe-repositories --region "$r" \
    --query 'repositories[].[repositoryName,encryptionConfiguration.encryptionType,encryptionConfiguration.kmsKey]')"
  block "Secrets Manager secrets [name, kms key]" "$(q secretsmanager list-secrets --region "$r" \
    --query 'SecretList[].[Name,KmsKeyId]')"

  # --- Logging / monitoring ------------------------------------------------------
  block "CloudWatch log groups [name, stored bytes, retention days, kms key]" "$(q logs describe-log-groups --region "$r" \
    --query 'logGroups[].[logGroupName,storedBytes,retentionInDays,kmsKeyId]')"
  block "CloudWatch alarms" "$(q cloudwatch describe-alarms --region "$r" \
    --query 'MetricAlarms[].[AlarmName,StateValue]')"
  block "CloudTrail trails [name, bucket, kms key, multi-region]" "$(q cloudtrail describe-trails --region "$r" \
    --no-include-shadow-trails --query 'trailList[].[Name,S3BucketName,KmsKeyId,IsMultiRegionTrail]')"
}

echo "AWS cost audit - account $ACCOUNT - $(date '+%Y-%m-%d %H:%M')"
echo "Scanning regions: $(printf '%s ' $REGIONS)"
echo

for r in $REGIONS; do
  audit_region "$r" > "$TMP/$r.out" &
done
wait

for r in $REGIONS; do
  if [ -s "$TMP/$r.out" ]; then
    echo "== $r =="
    cat "$TMP/$r.out"
    echo
  fi
done

# --- S3 (global) ---------------------------------------------------------------------
echo "== S3 buckets (global) =="
buckets=$(q s3api list-buckets --query 'Buckets[].Name')
if [ -z "$buckets" ]; then
  echo "      (none)"
else
  for b in $buckets; do
    loc=$(q s3api get-bucket-location --bucket "$b" --query LocationConstraint)
    loc=${loc:-us-east-1}
    enc=$(q s3api get-bucket-encryption --region "$loc" --bucket "$b" \
      --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.[SSEAlgorithm,KMSMasterKeyID]' | tr '\t' ' ')
    ver=$(q s3api get-bucket-versioning --region "$loc" --bucket "$b" --query Status)
    sum=$(aws s3 ls "s3://$b" --region "$loc" --recursive --summarize 2>/dev/null |
      awk '/Total Objects:/{o=$3} /Total Size:/{s=$3} END{printf "%d objects, %.1f MiB", o, s/1048576}')
    printf '      %s  region=%s  %s  encryption=%s  versioning=%s\n' \
      "$b" "$loc" "${sum:-?}" "${enc:-?}" "${ver:-off}"
  done
fi
echo

# --- Cost Explorer (optional, USD 0.01 per call) -----------------------------------------
if $WITH_CE; then
  y=$(date +%Y); m=$((10#$(date +%m)))
  end=$(printf '%04d-%02d-01' "$y" "$m")
  if [ "$m" -eq 1 ]; then y=$((y - 1)); m=12; else m=$((m - 1)); fi
  start=$(printf '%04d-%02d-01' "$y" "$m")
  echo "== Cost by usage type, $start to $end (usage type prefix = region) =="
  aws ce get-cost-and-usage --region us-east-1 --output text \
    --time-period "Start=$start,End=$end" --granularity MONTHLY --metrics UnblendedCost \
    --group-by Type=DIMENSION,Key=USAGE_TYPE \
    --query 'ResultsByTime[0].Groups[].[Keys[0],Metrics.UnblendedCost.Amount]' 2>/dev/null |
    awk '$2 > 0.0001 {printf "      %-45s USD %.4f\n", $1, $2}' | sort -k3 -rn
  echo
fi

# --- Suggested clean-up -----------------------------------------------------------------
echo "== Suggested KMS clean-up (NOT executed - review first) =="
fixes=$(cat "$TMP"/*.fix 2>/dev/null)
if [ -z "$fixes" ]; then
  echo "      (no active customer managed KMS keys found)"
else
  cat <<'EOF'
  WARNING: once the waiting period ends, deletion is permanent and anything encrypted
  with the key (S3 objects, EBS volumes, secrets, log groups, Terraform state...)
  becomes unreadable. Check the "kms key" columns above first.
  Scheduling deletion stops the monthly fee right away; undo it during the waiting
  period with:  aws kms cancel-key-deletion --region <region> --key-id <id>

EOF
  printf '%s\n' "$fixes" | sed 's/^/  /'
fi
