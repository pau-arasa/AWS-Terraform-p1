resource "aws_kms_key" "bot_token" {
  description             = "Encrypt the Botanica Telegram token"
  enable_key_rotation     = true
  deletion_window_in_days = 30
}

resource "aws_kms_alias" "bot_token" {
  name          = "alias/${local.name}-bot-token"
  target_key_id = aws_kms_key.bot_token.key_id
}

resource "aws_ssm_parameter" "bot_token" {
  name             = "/${var.project_name}/${var.environment}/botanica/telegram-token"
  description      = "Botanica Telegram token; read by the bot instance role"
  type             = "SecureString"
  tier             = "Standard"
  key_id           = aws_kms_key.bot_token.arn
  value_wo         = var.bot_token
  value_wo_version = var.bot_token_version
}
