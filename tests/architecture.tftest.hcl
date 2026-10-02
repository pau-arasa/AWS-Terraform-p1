mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_availability_zones" {
    defaults = { names = ["eu-north-1a", "eu-north-1b", "eu-north-1c"] }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws", dns_suffix = "amazonaws.com" }
  }
  mock_data "aws_ami" {
    defaults = { architecture = "x86_64", platform = "", root_device_name = "/dev/sda1" }
  }
}

variables {
  bot_token = "test-only-token"
}

run "architecture_defaults" {
  command = plan
  assert {
    condition     = toset([for service in local.services : service.port]) == toset([80, 8080, 8081]) && length(module.load_balancer.target_group_arns) == 3
    error_message = "All three application listeners and target groups must be configured."
  }
  assert {
    condition     = length(module.network.private_subnet_ids) == 2 && var.web_capacity.desired == 2
    error_message = "Default web capacity must match the two-subnet architecture."
  }
  assert {
    condition     = alltrue([for rule in aws_vpc_security_group_ingress_rule.web_alb : rule.cidr_ipv4 == null]) && length(aws_vpc_security_group_ingress_rule.web_alb) == 3
    error_message = "Web ingress must use source security groups rather than public CIDRs."
  }
  assert {
    condition     = aws_ssm_parameter.bot_token.type == "SecureString" && aws_ssm_parameter.bot_token.value_wo_version == 1 && aws_kms_key.bot_token.enable_key_rotation
    error_message = "Token must use SecureString, write-only versioning and a rotating encryption key."
  }
  assert {
    condition     = var.ami_id == "ami-0339082da191e427e" && var.aws_region == "eu-north-1"
    error_message = "Defaults must use the user's AMI and region."
  }
  assert {
    condition     = !strcontains(local.bot_user_data, "test-only-token") && !strcontains(local.web_user_data, "test-only-token")
    error_message = "User data must never contain the actual token."
  }
  assert {
    condition     = strcontains(local.web_user_data, "return 503") && !strcontains(local.bot_user_data, "docker run")
    error_message = "Missing application inputs must leave deployment explicitly pending."
  }
}

run "invalid_capacity" {
  command = plan
  variables {
    web_capacity = { min = 2, desired = 1, max = 2 }
  }
  expect_failures = [var.web_capacity]
}

run "application_bootstrap" {
  command = plan
  variables {
    bot_container_image  = "docker.io/example/botanica:1.0"
    get_img_upstream_url = "https://images.example.com"
    bot_token_version    = 2
  }
  assert {
    condition     = strcontains(local.bot_user_data, "--with-decryption") && strcontains(local.bot_user_data, "--env-file /run/botanica/token.env") && strcontains(local.bot_user_data, "TELEGRAM_TOKEN=") && !strcontains(local.bot_user_data, "test-only-token")
    error_message = "Container startup must retrieve the secret on the instance."
  }
  assert {
    condition     = strcontains(local.web_user_data, "proxy_ssl_verify on") && strcontains(local.web_user_data, "https://images.example.com")
    error_message = "Optional image upstream must use verified TLS."
  }
}

run "network" {
  command = apply
  module {
    source = "./modules/network"
  }
  variables {
    name = "deep-dive-test"
  }
  assert {
    condition     = aws_vpc.this.cidr_block == "10.0.0.0/16" && aws_vpc.this.enable_dns_support && aws_vpc.this.enable_dns_hostnames
    error_message = "VPC and DNS must match the diagram."
  }
  assert {
    condition = (
      aws_subnet.public["a"].cidr_block == "10.0.1.0/24" &&
      aws_subnet.public["b"].cidr_block == "10.0.2.0/24" &&
      aws_subnet.private["a"].cidr_block == "10.0.11.0/24" &&
      aws_subnet.private["b"].cidr_block == "10.0.12.0/24" &&
      !aws_subnet.private["a"].map_public_ip_on_launch && !aws_subnet.private["b"].map_public_ip_on_launch
    )
    error_message = "Subnet CIDRs and public-IP isolation must match the diagram."
  }
  assert {
    condition     = aws_nat_gateway.this.subnet_id == aws_subnet.public["a"].id && alltrue([for route in aws_route.private_nat : route.nat_gateway_id == aws_nat_gateway.this.id])
    error_message = "Both private routes must use the single NAT in public subnet a."
  }
}

run "load_balancer" {
  command = plan
  module {
    source = "./modules/load_balancer"
  }
  variables {
    name                       = "deep-dive-test"
    vpc_id                     = "vpc-0123456789abcdef0"
    public_subnet_ids          = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
    security_group_id          = "sg-0123456789abcdef0"
    enable_deletion_protection = false
    services = {
      roskilde = { port = 80, health_check_path = "/healthz" }
      landing2 = { port = 8080, health_check_path = "/healthz" }
      get-img  = { port = 8081, health_check_path = "/healthz" }
    }
  }
  assert {
    condition     = !aws_lb.this.internal && length(aws_lb.this.subnets) == 2 && toset([for listener in aws_lb_listener.service : listener.port]) == toset([80, 8080, 8081])
    error_message = "Public ALB must span two subnets and expose all three ports."
  }
  assert {
    condition     = alltrue([for name, group in aws_lb_target_group.service : group.port == aws_lb_listener.service[name].port && group.health_check[0].path == "/healthz"])
    error_message = "Each listener must forward to the matching instance port and health check."
  }
}

run "web_compute" {
  command = plan
  module {
    source = "./modules/compute"
  }
  variables {
    name                  = "deep-dive-test-web"
    ami_id                = "ami-00bba0a79d0d78c05"
    root_device_name      = "/dev/sda1"
    instance_type         = "t3.micro"
    subnet_ids            = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
    security_group_id     = "sg-0123456789abcdef0"
    instance_profile_name = "deep-dive-test-web"
    min_size              = 2
    desired_capacity      = 2
    max_size              = 2
    health_check_type     = "ELB"
    rolling_min_healthy   = 100
    rolling_max_healthy   = 200
    user_data             = "#!/bin/bash\ntrue\n"
    tags                  = { Role = "web" }
  }
  assert {
    condition     = aws_launch_template.this.metadata_options[0].http_tokens == "required" && !aws_launch_template.this.network_interfaces[0].associate_public_ip_address
    error_message = "Instances must require IMDSv2 and have no public IP."
  }
  assert {
    condition     = one(aws_launch_template.this.block_device_mappings).device_name == "/dev/sda1" && one(aws_launch_template.this.block_device_mappings).ebs[0].encrypted
    error_message = "Root disk mapping must follow the selected AMI and use encryption."
  }
  assert {
    condition     = aws_autoscaling_group.this.desired_capacity == 2 && length(aws_autoscaling_group.this.vpc_zone_identifier) == 2
    error_message = "Web compute must use two subnets with two desired instances."
  }
}

run "bot_compute" {
  command = plan
  module {
    source = "./modules/compute"
  }
  variables {
    name                  = "deep-dive-test-bot"
    ami_id                = "ami-00bba0a79d0d78c05"
    root_device_name      = "/dev/sda1"
    instance_type         = "t3.micro"
    subnet_ids            = ["subnet-0123456789abcdef0"]
    security_group_id     = "sg-0123456789abcdef0"
    instance_profile_name = "deep-dive-test-bot"
    min_size              = 1
    desired_capacity      = 1
    max_size              = 1
    health_check_type     = "EC2"
    rolling_min_healthy   = 0
    rolling_max_healthy   = 100
    user_data             = "#!/bin/bash\ntrue\n"
    tags                  = { Role = "bot" }
  }
  assert {
    condition     = aws_autoscaling_group.this.min_size == 1 && aws_autoscaling_group.this.max_size == 1 && aws_autoscaling_group.this.instance_refresh[0].preferences[0].min_healthy_percentage == 0 && aws_autoscaling_group.this.instance_refresh[0].preferences[0].max_healthy_percentage == 100
    error_message = "Bot group must remain a singleton and terminate first during refresh."
  }
}
