resource "aws_security_group" "alb" {
  name_prefix = "${local.name}-alb-"
  description = "Public HTTP listeners"
  vpc_id      = module.network.vpc_id
  tags        = { Name = "${local.name}-alb" }
}

resource "aws_security_group" "web" {
  name_prefix = "${local.name}-web-"
  description = "Web traffic from ALB only; management through SSM"
  vpc_id      = module.network.vpc_id
  tags        = { Name = "${local.name}-web" }
}

resource "aws_security_group" "bot" {
  name_prefix = "${local.name}-bot-"
  description = "Outbound-only bot; management through SSM"
  vpc_id      = module.network.vpc_id
  tags        = { Name = "${local.name}-bot" }
}

locals {
  listener_ingress = {
    for pair in setproduct(keys(local.services), var.allowed_http_cidrs) :
    "${pair[0]}:${pair[1]}" => { port = local.services[pair[0]].port, cidr = pair[1] }
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  for_each          = local.listener_ingress
  security_group_id = aws_security_group.alb.id
  description       = "Public listener ${each.value.port}"
  cidr_ipv4         = each.value.cidr
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
}

resource "aws_vpc_security_group_egress_rule" "alb_web" {
  for_each                     = local.services
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_ingress_rule" "web_alb" {
  for_each                     = local.services
  security_group_id            = aws_security_group.web.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

resource "aws_vpc_security_group_egress_rule" "hosts" {
  for_each = { web = aws_security_group.web.id, bot = aws_security_group.bot.id }

  security_group_id = each.value
  description       = "Package downloads, SSM and external APIs through NAT"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
