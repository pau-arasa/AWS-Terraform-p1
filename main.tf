module "network" {
  source             = "./modules/network"
  name               = local.name
  availability_zones = var.availability_zones
}

module "load_balancer" {
  source                     = "./modules/load_balancer"
  name                       = local.name
  vpc_id                     = module.network.vpc_id
  public_subnet_ids          = module.network.public_subnet_ids
  security_group_id          = aws_security_group.alb.id
  services                   = local.services
  enable_deletion_protection = var.enable_alb_deletion_protection

  depends_on = [module.network]
}

module "web" {
  source                = "./modules/compute"
  name                  = "${local.name}-web"
  ami_id                = local.ami_id
  root_device_name      = data.aws_ami.selected.root_device_name
  instance_type         = var.web_instance_type
  subnet_ids            = module.network.private_subnet_ids
  security_group_id     = aws_security_group.web.id
  instance_profile_name = aws_iam_instance_profile.host["web"].name
  min_size              = var.web_capacity.min
  desired_capacity      = var.web_capacity.desired
  max_size              = var.web_capacity.max
  target_group_arns     = values(module.load_balancer.target_group_arns)
  health_check_type     = "ELB"
  rolling_min_healthy   = 100
  rolling_max_healthy   = 200
  user_data             = local.web_user_data
  tags                  = merge(local.tags, { Role = "web" })

  depends_on = [module.network, aws_iam_role_policy_attachment.ssm]
}

resource "aws_autoscaling_policy" "web_cpu" {
  count                  = var.web_capacity.max > var.web_capacity.min ? 1 : 0
  name                   = "${local.name}-web-cpu"
  autoscaling_group_name = module.web.autoscaling_group_name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = 60
  }
}

module "bot" {
  source                = "./modules/compute"
  name                  = "${local.name}-bot"
  ami_id                = local.ami_id
  root_device_name      = data.aws_ami.selected.root_device_name
  instance_type         = var.bot_instance_type
  subnet_ids            = [module.network.private_subnet_ids[0]]
  security_group_id     = aws_security_group.bot.id
  instance_profile_name = aws_iam_instance_profile.host["bot"].name
  min_size              = 1
  desired_capacity      = 1
  max_size              = 1
  health_check_type     = "EC2"
  rolling_min_healthy   = 0
  rolling_max_healthy   = 100
  user_data             = local.bot_user_data
  tags                  = merge(local.tags, { Role = "bot" })

  depends_on = [module.network, aws_iam_role_policy_attachment.ssm, aws_iam_role_policy.bot_token]
}
