#!/bin/bash
# Update the existing web hosts one at a time without a Terraform instance refresh.
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
project_dir=$(dirname "$script_dir")
region=${AWS_REGION:-eu-north-1}
asg=${1:-deep-dive-dev-web}
revision=${2:-$(terraform -chdir="$project_dir" console <<<'var.roskilde_revision' | tr -d '"')}
if [[ ! "$revision" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Expected a full 40-character lowercase Git commit SHA." >&2
  exit 1
fi
payload=$(base64 -w0 "$script_dir/deploy-roskilde.sh")
commands="set -eu
cloud-init status --wait >/dev/null
command -v nginx >/dev/null
printf '%s' '$payload' | base64 --decode | bash -s -- '$revision'
nginx -t
systemctl reload nginx
curl --fail --silent --show-error http://127.0.0.1/healthz
test \"\$(curl --fail --silent --show-error http://127.0.0.1/deployment-revision.txt)\" = '$revision'
curl --fail --silent --show-error -o /dev/null http://127.0.0.1/assets/hero.png"
parameters=$(printf '%s' "$commands" | python3 -c 'import json,sys; print(json.dumps({"commands": [sys.stdin.read()], "executionTimeout": ["600"]}))')

instances=$(aws autoscaling describe-auto-scaling-groups --region "$region" \
  --auto-scaling-group-names "$asg" \
  --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`].InstanceId' \
  --output text)
if [[ -z "$instances" || "$instances" = None ]]; then
  echo "No InService instances found in $asg ($region)." >&2
  exit 1
fi
for instance in $instances; do
  echo "Deploying Roskilde to $instance"
  command_id=$(aws ssm send-command --region "$region" --document-name AWS-RunShellScript \
    --instance-ids "$instance" --parameters "$parameters" \
    --comment "Deploy Roskilde $revision" --query Command.CommandId --output text)
  status=Pending
  for attempt in $(seq 1 120); do
    sleep 5
    if ! status=$(aws ssm get-command-invocation --region "$region" \
      --command-id "$command_id" --instance-id "$instance" \
      --query Status --output text 2>&1); then
      # Run Command results may not be visible immediately after SendCommand.
      if [[ "$status" == *InvocationDoesNotExist* ]]; then
        status=Pending
        continue
      fi
      printf '%s\n' "$status" >&2
      exit 1
    fi
    case "$status" in
      Pending|InProgress|Delayed) ;;
      *) break ;;
    esac
  done
  aws ssm get-command-invocation --region "$region" \
    --command-id "$command_id" --instance-id "$instance" \
    --query '{Status:Status,Output:StandardOutputContent,Error:StandardErrorContent}'
  if [[ "$status" != Success ]]; then
    echo "Deployment failed or timed out on $instance; stopping before the next host." >&2
    exit 1
  fi
done
