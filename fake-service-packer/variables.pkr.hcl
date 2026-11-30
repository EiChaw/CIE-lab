variable "owner" {
  type        = string
  description = "Prefix for AMI names"
  default     = "hcloud"
}

# Not used by fake_service_images.pkr.hcl (each service sets its own region in
# var.services). Kept for local single-region templates.
variable "aws_region" {
  type        = string
  description = "AWS Region for single-region images"
  default     = "ap-southeast-1"
}

variable "aws_instance_type" {
  type        = string
  description = "Instance type for the temporary build instance"
  default     = "t2.small"
}


################################################################################
# fake-service AMIs (used by fake_service_images.pkr.hcl)
################################################################################
variable "fake_service_version" {
  type        = string
  description = "fake-service release to bake in (without the leading v)"
  default     = "0.26.2"
}

variable "common_tags" {
  type        = map(string)
  description = "Tags added to every fake-service AMI and snapshot"
  default = {
    Project   = "fake-service-peering"
    ManagedBy = "packer"
  }
}

# Chain: customer-profile -> account -> statement
# port          = the port the app listens on INSIDE the instance (ALB target port)
# upstream_uris = no port: callers hit the next service's internal ALB on port 80,
#                 and the ALB forwards to the instance port (9091 / 9093).
variable "services" {
  type = map(object({
    region        = string
    display_name  = string
    message       = string
    port          = number
    upstream_uris = string
  }))
  default = {
    "customer-profile" = {
      region        = "ap-southeast-1"
      display_name  = "customer-profile-svc"
      message       = "Customer Profile Service"
      port          = 9095
      upstream_uris = "http://account.internal.dashboardhcloud.click"
    }
    "account" = {
      region        = "ap-northeast-1"
      display_name  = "account-svc"
      message       = "Account Service"
      port          = 9091
      upstream_uris = "http://statement.internal.dashboardhcloud.click"
    }
    "statement" = {
      region        = "ap-northeast-1"
      display_name  = "statement-svc"
      message       = "Statement Service"
      port          = 9093
      upstream_uris = ""
    }
  }
}
