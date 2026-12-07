data "terraform_remote_state" "vpc" {
  backend = "local"
  config = {
    path = "${path.module}/../02-vpc/terraform.tfstate"
  }
}

locals {
  net = data.terraform_remote_state.vpc.outputs
}

#############################################################
# Security group for the hub endpoint ENIs.
# Allows HTTPS from the hub and every spoke CIDR.
#############################################################

resource "aws_security_group" "vpc_endpoint_sg" {
  name        = "${var.project}-hub-vpc-endpoint-sg"
  description = "Hub interface endpoints: HTTPS from hub and spoke VPCs"
  vpc_id      = local.net.vpc_ids["hub"]

  tags = {
    Name = "${var.project}-hub-vpc-endpoint-sg"
  }
}

resource "aws_vpc_security_group_ingress_rule" "vpc_endpoint_https" {
  for_each = local.net.vpc_cidrs

  security_group_id = aws_security_group.vpc_endpoint_sg.id
  cidr_ipv4         = each.value
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  description       = "HTTPS from ${each.key}"
}

resource "aws_vpc_security_group_egress_rule" "vpc_endpoint_all" {
  security_group_id = aws_security_group.vpc_endpoint_sg.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "All outbound"
}

#############################################################
# Interface endpoints in the hub: ssm, ssmmessages,
# ec2messages, s3.
#
# private_dns_enabled = false on purpose: the AWS-managed
# private DNS is only visible inside the hub VPC, never in
# peered spokes. route53.tf creates self-managed private
# hosted zones with the standard names and shares them with
# every VPC instead.
#############################################################

resource "aws_vpc_endpoint" "interface" {
  for_each = toset(var.interface_services)

  vpc_id              = local.net.vpc_ids["hub"]
  service_name        = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = local.net.subnet_ids["hub"]
  security_group_ids  = [aws_security_group.vpc_endpoint_sg.id]
  private_dns_enabled = false

  tags = {
    Name = "${var.project}-hub-${each.key}-endpoint"
  }
}
