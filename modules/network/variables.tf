variable "name" {
  type = string
}

variable "availability_zones" {
  type    = list(string)
  default = []
}
