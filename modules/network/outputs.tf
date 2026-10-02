output "vpc_id" {
  value = aws_vpc.this.id
}

output "public_subnet_ids" {
  value = [for key in ["a", "b"] : aws_subnet.public[key].id]
}

output "private_subnet_ids" {
  value = [for key in ["a", "b"] : aws_subnet.private[key].id]
}
