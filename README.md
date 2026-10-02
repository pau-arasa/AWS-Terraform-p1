# Deep-dive AWS infrastructure

Terraform implementation of [deep-dive-architecture.drawio](deep-dive-architecture.drawio), using **eu-north-1** and the x86_64 Ubuntu AMI **ami-0339082da191e427e**. The public [Roskilde landing page](https://github.com/pau-arasa/Roskilde-landingpage) is deployed directly to nginx; the other application repositories are pending.

## Architecture

![AWS infrastructure architecture diagram](Diagram.png)

| Diagram element | Provisioned resources |
| --- | --- |
| VPC | `10.0.0.0/16`, DNS support and hostnames enabled |
| AZ a | Public `10.0.1.0/24`, private `10.0.11.0/24` |
| AZ b | Public `10.0.2.0/24`, private `10.0.12.0/24` |
| Internet access | Internet gateway, one NAT gateway and Elastic IP in public subnet a; both private subnets use that NAT |
| Application Load Balancer | Public ALB in both public subnets; three listeners and three target groups |
| Web tier | Launch template and ASG across both private subnets; min/desired/max = 2 by default |
| Botanica bot | Docker host in private subnet a; ASG min/desired/max = 1, no inbound rules |
| Management | SSM instance profiles, Python, AWS CLI and SSM agent; no SSH keys or inbound SSH |
| Token | SSM SecureString encrypted with a dedicated rotating KMS key; bot role can decrypt this parameter |
| Terraform state | `s3://s3-deepdive-tfstate-bucket-676767/terraform.tfstate`; private, encrypted, versioned bucket with S3 lockfile locking |
| Ansible module transfers | Separate private, encrypted S3 bucket with one-day object expiration; state bucket stays dedicated to state |

| ALB port | Instance port | Service | Initial behavior |
| --- | --- | --- | --- |
| 80 | 80 | Roskilde | Pinned public repository served from `/srv/roskilde` |
| 8080 | 8080 | Landing 2 | Explicit infrastructure bootstrap page in `/srv/landing2` |
| 8081 | 8081 | get-img | HTTP 503 until the existing application is deployed or an HTTPS upstream is configured |

All three nginx servers expose `/healthz` for ALB checks. On newly bootstrapped Roskilde hosts this endpoint exists only after the site files are deployed. The other two checks verify nginx availability and do not establish that application deployment has finished. Web inbound traffic is allowed only from the ALB security group. Hosts have no public IPs and require IMDSv2. Root volumes are encrypted gp3 disks of 30 GiB.

The single NAT is an availability dependency for outbound access in both AZs. The bot stays in private subnet a as drawn. Bot replacement stops the old instance before starting another, introducing downtime and avoiding overlapping pollers. Web refresh can temporarily launch extra instances. The pinned AMI must be accessible in your AWS account, support x86_64, systemd and cloud-init, and use Amazon Linux 2023 or Ubuntu/Debian. Terraform looks up its root device name and checks architecture during planning.

## Repository layout

```text
bootstrap/            Separate state-bucket stack (initially local state)
modules/network/      VPC, subnets, gateways and routing
modules/load_balancer/ ALB, listeners and target groups
modules/compute/      Reusable private EC2 launch template and ASG
templates/            OS bootstrap, nginx configuration and Docker service
scripts/              Shared Roskilde deployment and SSM rollout to existing hosts
tests/                Mocked infrastructure tests; no real AWS resources
main.tf               Connects the network, ALB and two compute groups
security.tf           Security groups and traffic rules
iam.tf                EC2 roles, SSM access and token read permissions
secrets.tf            KMS key and write-only SecureString parameter
management.tf         Ansible SSM transfer bucket
variables.tf          Inputs and validation
outputs.tf            Application URLs and management connection details
versions.tf           Provider constraints and fully configured S3 backend
terraform.tfvars.example
```

## Provision

Install Terraform >= 1.11 and AWS CLI, authenticate to the intended AWS account, and verify `aws sts get-caller-identity`. Use the same AWS credential chain for the provider and backend. AWS credentials are never configured in Terraform files. The operator needs permissions for these resources and IAM pass-role; an account administrator may also need to allow creation of the Auto Scaling service-linked role.

1. Create the state bucket with the separate bootstrap stack:

   ```bash
   terraform -chdir=bootstrap init
   terraform -chdir=bootstrap plan -out=bootstrap.tfplan
   terraform -chdir=bootstrap apply bootstrap.tfplan
   ```

   The bucket name is hardcoded as `s3-deepdive-tfstate-bucket-676767`. If it already exists in your account, run `terraform -chdir=bootstrap import aws_s3_bucket.state s3-deepdive-tfstate-bucket-676767` before planning instead of trying to create it again. Bootstrap state lives locally at `bootstrap/terraform.tfstate`; retain a secure backup. The bucket has `prevent_destroy` and `force_destroy = false`.

   The application backend is fully configured in `versions.tf`. It writes `terraform.tfstate` directly to the bucket, with no directory prefix or backend configuration file. The backend region is fixed at `eu-north-1`. This configuration uses one state object; use it for this project's single environment.

2. Configure the project (the Telegram token has a default in `variables.tf`):

   ```bash
   cp terraform.tfvars.example terraform.tfvars
   terraform init
   terraform validate
   terraform plan -out=deployment.tfplan
   ```

   Review the plan, then provision it:

   ```bash
   terraform apply deployment.tfplan
   terraform output application_urls
   terraform output ansible_connection
   ```

   Terraform uses the configured default to create the diagram's SecureString even when Docker image deployment is deferred. The token is stored in plaintext in `variables.tf`. Terraform uses an **ephemeral** variable and `value_wo`, so plaintext is excluded from saved plans and state. To override the default, supply `TF_VAR_bot_token` for both plan and apply; ephemeral overrides are not retained in saved plans. Never put secrets in extra user-data commands. [Write-only parameter documentation](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssm_parameter.html).

3. Check each URL's `/healthz`. Use the ASG names from `terraform output autoscaling_groups` to locate the instances. Verify the three target groups report healthy targets before deploying the applications.

The S3 backend uses `use_lockfile = true`, rather than a DynamoDB locking table. The Terraform operator needs `s3:ListBucket` on `s3-deepdive-tfstate-bucket-676767`, `s3:GetObject`/`s3:PutObject` on `terraform.tfstate`, and `s3:GetObject`/`s3:PutObject`/`s3:DeleteObject` on `terraform.tfstate.tflock`. [S3 backend documentation](https://developer.hashicorp.com/terraform/language/backend/s3).

## Connect and deploy the existing applications

Instances carry `Project`, `Environment` and `Role` (`web` or `bot`) tags. Use those tags in the `amazon.aws.aws_ec2` dynamic inventory and configure hostnames as EC2 instance IDs for the SSM connection. Use `terraform output -json ansible_connection` to obtain region, transfer bucket and connection values. On the Ansible controller, install the `amazon.aws` collection, boto3/botocore, and AWS's Session Manager plugin. Use `become: true` to run privileged tasks.

The controller needs EC2 describe/inventory permissions, SSM session permissions and S3 GetObject/PutObject/DeleteObject/GetBucketLocation/ListBucket access to the **Ansible transfer bucket**. Instance-side curl uses presigned URLs, so instance roles do not need bucket access. [Ansible SSM connection documentation](https://docs.ansible.com/projects/ansible/latest/collections/amazon/aws/aws_ssm_connection.html).

### Roskilde nginx deployment

Roskilde is a static site: the repository root contains `index.html`, CSS, JavaScript, fonts and images. It needs no Node.js process or build step. Port 80 serves the root site; the `alternatives/` preview variants are excluded. The form keeps the repository's current client-side behavior; nginx does not add an application submission backend.

`roskilde_revision` pins a full Git commit. Cloud-init downloads that commit from GitHub over HTTPS and publishes its files under `/srv/roskilde-releases/<commit>`. `/srv/roskilde` points to the selected release. Previous releases and the original placeholder are retained for recovery. New ASG instances deploy the same commit automatically.

To update already running hosts without replacing them, use the shared deployment script through SSM from the project directory:

```bash
bash scripts/deploy-roskilde-ssm.sh
```

This targets only the `deep-dive-dev-web` ASG and updates one InService host at a time. It waits for cloud-init, deploys the site, checks nginx, reloads it, and verifies the health endpoint, commit marker and hero image. The command stops on a failed host. Optional arguments are the ASG name and full commit SHA; `AWS_REGION` selects the region. The operator needs EC2 Auto Scaling describe and SSM SendCommand/GetCommandInvocation permissions.

Changing `roskilde_revision` in Terraform and applying updates the launch template and starts the existing web ASG rolling refresh. This persists the version for future replacements; an SSM-only update does not change the launch template. Review the plan before applying. Existing bootstrap hosts keep their original infrastructure-only health check until they are replaced with the updated bootstrap.

Verify the load-balanced site using the Roskilde URL from `terraform output -json application_urls`:

```bash
roskilde_url=$(terraform output -json application_urls | python3 -c 'import json,sys; print(json.load(sys.stdin)["roskilde"])')
curl -fsS "$roskilde_url/healthz"
curl -fsS "$roskilde_url/deployment-revision.txt"
curl -fsS "$roskilde_url/" | head
```

Deploy the second landing page to `/srv/landing2`, then replace the port 8081 nginx location with the appropriate get-img application or local reverse proxy once those repositories are available.

Optional inputs support initial application deployment:

- `get_img_upstream_url`: an HTTPS origin, for example `https://images.example.com`; nginx proxies the incoming path and query with certificate verification. An application that needs credentials or additional processing should be deployed through Ansible instead.
- `roskilde_revision`: a full Git commit from the public Roskilde repository; deployed by the shared script on every fresh web host.
- `bot_container_image`: a publicly pullable image reference, preferably pinned by digest. This creates a `botanica` systemd service; without it, the host has Docker installed and awaits deployment. Private registry authentication is left to the application deployment.
- `bot_token_env_name`: the token environment variable passed to the Botanica container; default `TELEGRAM_TOKEN`.
- `web_extra_user_data` / `bot_extra_user_data`: shell deployment commands appended to bootstrap and rerun on fresh instances. Use these only for commands without embedded secrets.

The optional bot service fetches the token using the instance profile at every start, writes an environment file under root-only `/run/botanica`, and passes it to Docker. Container environment values remain visible to root and Docker administrators. Logs rotate locally. Use SSM to inspect `journalctl -u botanica` and `/var/log/cloud-init-output.log`.

Changes made only through Ansible do not survive an ASG replacement automatically. Before treating the applications as ready for service, use a baked AMI or persistent bootstrap commands that deploy pinned app versions on every fresh instance. Keep `/healthz` available, or update the target-group checks to the deployed application's readiness endpoint.

## Rotate the token and adjust capacity

Provide the replacement token in `TF_VAR_bot_token`, increment `bot_token_version` in your variables, and plan/apply. Write-only token values are not compared for drift; the revision triggers the parameter update. If the optional bot service is configured, the revision also changes user data and triggers a singleton replacement. If the bot is managed by Ansible, restart its service through SSM to reread the token.

The default web group stays at two instances. Increasing `web_capacity.max` above `min` enables a CPU target-tracking policy with a 60% target. Terraform continues to manage desired capacity, so a later apply can reset it to the configured `desired` value. The bot remains fixed at one instance.

## Local verification

```bash
terraform init -backend=false
terraform fmt -check -recursive
terraform validate
terraform test
terraform -chdir=bootstrap init
terraform -chdir=bootstrap validate
terraform -chdir=bootstrap test
```

Tests use a mocked AWS provider. They check the diagram's network, listeners, ASG capacities, instance isolation, token handling and application bootstrap branches without contacting AWS. They do not verify AMI permissions, package installation or application behavior on running instances; an authenticated plan and a deployment smoke check cover those.

## Teardown

Destroy the application stack separately from bootstrap, supplying the ephemeral token input again. If ALB deletion protection was enabled, disable it and apply before destroying. The Ansible transfer bucket must be empty; wait for expiration or remove remaining transfer objects. The bootstrap state bucket remains protected, versioned and independent of application teardown.
