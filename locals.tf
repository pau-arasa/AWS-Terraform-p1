locals {
  name = "${var.project_name}-${var.environment}"
  tags = merge(var.tags, {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  })

  services = {
    roskilde = { port = 80, health_check_path = "/healthz" }
    landing2 = { port = 8080, health_check_path = "/healthz" }
    get-img  = { port = 8081, health_check_path = "/healthz" }
  }

  ami_id = var.ami_id != null ? var.ami_id : data.aws_ssm_parameter.al2023[0].value

  common_bootstrap = templatefile("${path.module}/templates/common.sh.tftpl", { aws_region = var.aws_region })
  web_user_data = templatefile("${path.module}/templates/web.sh.tftpl", {
    common_bootstrap     = local.common_bootstrap
    roskilde_revision    = var.roskilde_revision
    roskilde_deploy      = file("${path.module}/scripts/deploy-roskilde.sh")
    get_img_upstream_url = var.get_img_upstream_url
    extra_user_data      = var.web_extra_user_data
  })
  bot_user_data = templatefile("${path.module}/templates/bot.sh.tftpl", {
    common_bootstrap = local.common_bootstrap
    aws_region       = var.aws_region
    parameter_name   = aws_ssm_parameter.bot_token.name
    container_image  = var.bot_container_image
    token_env_name   = var.bot_token_env_name
    token_version    = var.bot_token_version
    extra_user_data  = var.bot_extra_user_data
  })
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

data "aws_ssm_parameter" "al2023" {
  count = var.ami_id == null ? 1 : 0
  name  = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_ami" "selected" {
  filter {
    name   = "image-id"
    values = [local.ami_id]
  }

  lifecycle {
    postcondition {
      condition     = self.architecture == "x86_64" && self.platform != "windows"
      error_message = "The selected AMI must be x86_64 Linux for the configured instance types and bootstrap."
    }
  }
}
