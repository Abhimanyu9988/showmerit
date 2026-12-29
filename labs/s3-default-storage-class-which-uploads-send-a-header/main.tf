terraform {
  required_providers { aws = { source = "hashicorp/aws" } }
}
variable "endpoint" { type = string }
variable "class" {
  type    = string
  default = null
}
provider "aws" {
  region                      = "eu-central-1"
  s3_use_path_style           = true
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  endpoints { s3 = var.endpoint }
}
resource "aws_s3_object" "o" {
  bucket        = "lab"
  key           = "tf"
  content       = "hello"
  storage_class = var.class
}
