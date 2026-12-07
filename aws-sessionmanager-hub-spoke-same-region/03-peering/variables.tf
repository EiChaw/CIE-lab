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
