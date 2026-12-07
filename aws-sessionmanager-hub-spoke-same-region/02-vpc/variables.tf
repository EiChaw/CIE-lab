variable "region" {
  description = "Region for the hub and both spokes."
  type        = string
  default     = "ap-northeast-1"
}

variable "project" {
  description = "Name prefix and project tag."
  type        = string
  default     = "hubspoke"
}

variable "environment" {
  description = "Environment tag."
  type        = string
  default     = "dev"
}

variable "vpcs" {
  description = "Hub and spoke VPCs. Each gets one private subnet per AZ (first N AZs) and no internet access."
  type = map(object({
    cidr            = string
    private_subnets = list(string)
  }))
  default = {
    hub = {
      cidr            = "10.0.0.0/16"
      private_subnets = ["10.0.1.0/24", "10.0.2.0/24"]
    }
    spoke1 = {
      cidr            = "10.1.0.0/16"
      private_subnets = ["10.1.1.0/24", "10.1.2.0/24"]
    }
    spoke2 = {
      cidr            = "10.2.0.0/16"
      private_subnets = ["10.2.1.0/24", "10.2.2.0/24"]
    }
  }
}
