output "application_urls" {
  description = "Public HTTP URLs for the three listeners."
  value       = module.load_balancer.application_urls
}

output "vpc_id" {
  value = module.network.vpc_id
}

output "subnets" {
  value = {
    public  = module.network.public_subnet_ids
    private = module.network.private_subnet_ids
  }
}

output "autoscaling_groups" {
  value = {
    web = module.web.autoscaling_group_name
    bot = module.bot.autoscaling_group_name
  }
}

output "bot_token_parameter_name" {
  description = "Parameter name only; the token is never output."
  value       = aws_ssm_parameter.bot_token.name
}

output "ansible_connection" {
  description = "Connection variables for amazon.aws.aws_ssm; inventory must discover instances by tags."
  value = {
    ansible_connection              = "amazon.aws.aws_ssm"
    ansible_aws_ssm_region          = var.aws_region
    ansible_aws_ssm_bucket_name     = aws_s3_bucket.ansible.bucket
    ansible_become                  = true
    ansible_become_user             = "root"
    ansible_aws_ssm_bucket_sse_mode = "AES256"
  }
}
