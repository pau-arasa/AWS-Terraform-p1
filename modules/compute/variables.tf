variable "name" {
  type = string
}

variable "ami_id" {
  type = string
}

variable "root_device_name" {
  type = string
}

variable "instance_type" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "security_group_id" {
  type = string
}

variable "instance_profile_name" {
  type = string
}

variable "min_size" {
  type = number
}

variable "desired_capacity" {
  type = number
}

variable "max_size" {
  type = number
}

variable "target_group_arns" {
  type    = list(string)
  default = []
}

variable "health_check_type" {
  type = string
}

variable "rolling_min_healthy" {
  type = number
}

variable "rolling_max_healthy" {
  type = number
}

variable "user_data" {
  type = string
}

variable "tags" {
  type = map(string)
}
