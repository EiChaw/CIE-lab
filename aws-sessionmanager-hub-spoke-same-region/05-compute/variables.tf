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

variable "instance_type" {
  description = "Instance type for the spoke test instances."
  type        = string
  default     = "t3.micro"
}

variable "custom_ami_name_filter" {
  description = "Name filter for the Packer AMI from 01-ami (Ubuntu 24.04 with the SSM Agent removed)."
  type        = string
  default     = "ec-ubuntu-no-ssm-agent-*"
}
