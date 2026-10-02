mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

run "state_backend" {
  command = plan
  assert {
    condition     = aws_s3_bucket_versioning.state.versioning_configuration[0].status == "Enabled" && !aws_s3_bucket.state.force_destroy
    error_message = "State bucket must preserve versions and prevent forced deletion."
  }
  assert {
    condition     = aws_s3_bucket_public_access_block.state.block_public_acls && aws_s3_bucket_public_access_block.state.block_public_policy && aws_s3_bucket_public_access_block.state.ignore_public_acls && aws_s3_bucket_public_access_block.state.restrict_public_buckets
    error_message = "State bucket must block all public access."
  }
  assert {
    condition     = strcontains(output.backend_configuration, "use_lockfile = true") && strcontains(output.backend_configuration, "eu-north-1") && strcontains(output.backend_configuration, "key          = \"terraform.tfstate\"") && aws_s3_bucket.state.bucket == "s3-deepdive-tfstate-bucket-676767"
    error_message = "Backend must use the hardcoded bucket, terraform.tfstate and S3 locking in the chosen region."
  }
}
