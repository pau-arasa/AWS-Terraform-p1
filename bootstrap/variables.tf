variable "aws_region" {
  description = "Region containing the state bucket."
  type        = string
  default     = "eu-north-1"
}

variable "project_name" {
  description = "Project prefix; use the same value as the root configuration."
  type        = string
  default     = "deep-dive"
}

variable "environment" {
  description = "Environment; use the same value as the root configuration."
  type        = string
  default     = "dev"
}
