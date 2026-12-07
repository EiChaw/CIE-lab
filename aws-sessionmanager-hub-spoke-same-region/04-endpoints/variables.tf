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

variable "interface_services" {
  description = "AWS services that get an interface endpoint in the hub, plus a self-managed private hosted zone shared with every VPC."
  type        = list(string)
  default     = ["ssm", "ssmmessages", "ec2messages", "s3"]
}
