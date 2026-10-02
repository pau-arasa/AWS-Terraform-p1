output "state_bucket_name" {
  value = aws_s3_bucket.state.bucket
}

output "backend_configuration" {
  description = "Backend settings already hardcoded in the root configuration; no backend config file is needed."
  value       = <<-CONFIG
    bucket       = "${aws_s3_bucket.state.bucket}"
    key          = "terraform.tfstate"
    region       = "${var.aws_region}"
    encrypt      = true
    use_lockfile = true
  CONFIG
}
