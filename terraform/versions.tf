terraform {
  required_version = ">= 1.9.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }

  # El backend se configura en terraform init, desde Actions o backend.hcl.
  backend "s3" {}
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.etiquetas
  }
}

provider "aws" {
  alias  = "secundaria"
  region = var.aws_region_secundaria

  default_tags {
    tags = merge(local.etiquetas, { Rol = "multiregion-dr" })
  }
}

# WAF de CloudFront requiere us-east-1.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

  default_tags {
    tags = local.etiquetas
  }
}
