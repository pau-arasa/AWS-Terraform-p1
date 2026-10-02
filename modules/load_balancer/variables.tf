variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "security_group_id" {
  type = string
}

variable "services" {
  type = map(object({ port = number, health_check_path = string }))
}

variable "enable_deletion_protection" {
  type    = bool
  default = false
}
