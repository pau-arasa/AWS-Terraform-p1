output "target_group_arns" {
  value      = { for name, tg in aws_lb_target_group.service : name => tg.arn }
  depends_on = [aws_lb_listener.service]
}

output "application_urls" {
  value = { for name, service in var.services : name => "http://${aws_lb.this.dns_name}:${service.port}" }
}
