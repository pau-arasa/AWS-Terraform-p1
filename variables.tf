variable "aws_region" {
  description = "Region used for all project resources and runtime AWS calls."
  type        = string
  default     = "eu-north-1"
}

variable "project_name" {
  description = "Lowercase project name used in resource names."
  type        = string
  default     = "deep-dive"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,23}$", var.project_name))
    error_message = "Use 2-24 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "environment" {
  description = "Environment name used in resource names and tags."
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,11}$", var.environment))
    error_message = "Use 2-12 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "tags" {
  description = "Additional tags; project, environment and ManagedBy tags are reserved."
  type        = map(string)
  default     = {}
}

variable "availability_zones" {
  description = "Optional explicit pair of AZ names. Otherwise select the first two available AZs."
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.availability_zones) == 0 || (length(var.availability_zones) == 2 && length(distinct(var.availability_zones)) == 2)
    error_message = "Provide either no AZs or exactly two distinct AZs."
  }
}

variable "allowed_http_cidrs" {
  description = "IPv4 networks allowed to access all three public ALB listeners."
  type        = set(string)
  default     = ["0.0.0.0/0"]

  validation {
    condition     = length(var.allowed_http_cidrs) > 0 && alltrue([for cidr in var.allowed_http_cidrs : can(cidrnetmask(cidr))])
    error_message = "Provide at least one valid IPv4 CIDR."
  }
}

variable "ami_id" {
  description = "Pinned x86_64 Linux AMI. Bootstrap supports Amazon Linux 2023 and Ubuntu/Debian. Set null to select AL2023."
  type        = string
  default     = "ami-0339082da191e427e"
}

variable "roskilde_revision" {
  description = "Full Git commit of the public Roskilde landing page deployed to nginx on every new web host."
  type        = string
  default     = "cc208421df838b624a97d2ad726923cda665f171"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9a-f]{40}$", var.roskilde_revision))
    error_message = "Pin Roskilde to a full 40-character lowercase Git commit SHA."
  }
}

variable "web_instance_type" {
  description = "x86_64 EC2 instance type for nginx hosts."
  type        = string
  default     = "t3.micro"
}

variable "bot_instance_type" {
  description = "x86_64 EC2 instance type for the Docker host."
  type        = string
  default     = "t3.micro"
}

variable "web_capacity" {
  description = "Web ASG capacity. Two instances by default; increasing max enables CPU target tracking."
  type = object({
    min     = number
    desired = number
    max     = number
  })
  default = { min = 2, desired = 2, max = 2 }

  validation {
    condition = (
      var.web_capacity.min >= 2 && var.web_capacity.min <= var.web_capacity.desired &&
      var.web_capacity.desired <= var.web_capacity.max &&
      alltrue([for n in values(var.web_capacity) : n == floor(n)])
    )
    error_message = "Capacity must use integers with 2 <= min <= desired <= max."
  }
}

variable "bot_token" {
  description = "Telegram token with a configured default; override via TF_VAR_bot_token. Excluded from plans and state."
  type        = string
  default     = "8612330206:AAHAH6Q5KmOGXtYFOi188unaqaMcsXyeoNQ"
  sensitive   = true
  ephemeral   = true

  validation {
    condition     = length(trimspace(var.bot_token)) > 0
    error_message = "Supply a nonempty Telegram bot token."
  }
}

variable "bot_token_version" {
  description = "Increment when rotating the token; write-only values cannot be compared for drift."
  type        = number
  default     = 1

  validation {
    condition     = var.bot_token_version >= 1 && var.bot_token_version == floor(var.bot_token_version)
    error_message = "Token version must be a positive integer."
  }
}

variable "bot_container_image" {
  description = "Optional public Docker image (prefer a digest). Empty installs Docker for later Ansible deployment."
  type        = string
  default     = ""

  validation {
    condition     = var.bot_container_image == "" || can(regex("^[A-Za-z0-9][A-Za-z0-9._/:@-]*$", var.bot_container_image))
    error_message = "Provide a Docker image reference without whitespace or shell metacharacters."
  }
}

variable "bot_token_env_name" {
  description = "Environment variable the Botanica image expects for its Telegram token."
  type        = string
  default     = "TELEGRAM_TOKEN"

  validation {
    condition     = can(regex("^[A-Za-z_][A-Za-z0-9_]*$", var.bot_token_env_name))
    error_message = "Provide a valid environment variable name."
  }
}

variable "get_img_upstream_url" {
  description = "Optional HTTPS origin (no path, credentials or query) proxied by nginx on port 8081."
  type        = string
  default     = ""

  validation {
    condition     = var.get_img_upstream_url == "" || can(regex("^https://[a-zA-Z0-9.-]+(:[0-9]+)?/?$", var.get_img_upstream_url))
    error_message = "Use an HTTPS origin such as https://images.example.com, or leave empty for Ansible deployment."
  }
}

variable "web_extra_user_data" {
  description = "Optional shell commands appended to web bootstrap; persists on replacement instances. Do not include secrets."
  type        = string
  default     = ""
}

variable "bot_extra_user_data" {
  description = "Optional shell commands appended to bot bootstrap; persists on replacement instances. Do not include secrets."
  type        = string
  default     = ""
}

variable "enable_alb_deletion_protection" {
  description = "Enable ALB deletion protection for environments that require it."
  type        = bool
  default     = false
}
