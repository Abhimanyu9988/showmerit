# ShowMerit's own copy of Joinbox (../../join). The join workflow applies it; nobody runs it by hand.
# The state lives in the pipeline's state bucket. The workflow passes the bucket name, which holds the account ID.

terraform {
  backend "s3" {
    key    = "showmerit-join/terraform.tfstate"
    region = "eu-central-1"
  }
}

provider "aws" {
  region = "eu-central-1"
  default_tags { tags = { app = "showmerit-join" } }
}

module "join" {
  source               = "../../join"
  name                 = "showmerit-join"
  domain               = "showmerit.com"
  from                 = "ShowMerit team <team@showmerit.com>"
  site_name            = "the ShowMerit team"
  site_origin          = "https://showmerit.com"
  thanks_url           = "https://showmerit.com/join/?welcome=1"
  left_url             = "https://showmerit.com/join/?left=1"
  error_url            = "https://showmerit.com/join/?link=expired"
  leave_page           = "https://showmerit.com/join/?leave="
  topics               = [for a in jsondecode(file("${path.module}/../../data/fix-alerts.json")).alerts : a.id]
  topics_url           = "https://showmerit.com/fixed-yet/topics.json"
  fix_url              = "https://showmerit.com/fixed-yet/?waiting=1"
  permissions_boundary = var.boundary
  resend_api_key       = var.resend_api_key
  welcome              = <<-EOT
    You're on the ShowMerit team.

    We rerun the labs behind our articles with the newest versions. When something we proved stops working, you'll hear
    it first, with what broke and the workaround.

    Want us to test or fix something? Tell us anytime on the join page.
  EOT
}

variable "boundary" { description = "The permissions boundary the deploy role requires on the function's role." }
variable "resend_api_key" {
  description = "Resend API key from the RESEND_API_KEY repo secret (TF_VAR_resend_api_key). Empty keeps SES."
  default     = ""
  sensitive   = true
}

output "endpoint" { value = module.join.endpoint }
output "function_name" { value = module.join.function_name }
output "dkim_records" { value = module.join.dkim_records }
