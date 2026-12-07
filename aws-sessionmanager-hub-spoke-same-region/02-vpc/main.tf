data "aws_availability_zones" "available" {
  state = "available"
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  # Flatten {vpc => [subnet cidrs]} into one map keyed "hub-0", "spoke1-1", ...
  subnets = merge([
    for vpc_key, vpc in var.vpcs : {
      for idx, cidr in vpc.private_subnets : "${vpc_key}-${idx}" => {
        vpc_key = vpc_key
        cidr    = cidr
        az      = data.aws_availability_zones.available.names[idx]
        idx     = idx
      }
    }
  ]...)
}

#############################################################
# VPCs (no IGW, no NAT)
#############################################################

resource "aws_vpc" "this" {
  for_each = var.vpcs

  cidr_block           = each.value.cidr
  enable_dns_support   = true # required for Route 53 private hosted zones
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project}-${each.key}-vpc"
    role = each.key == "hub" ? "hub" : "spoke"
  }
}

resource "aws_subnet" "private" {
  for_each = local.subnets

  vpc_id            = aws_vpc.this[each.value.vpc_key].id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az

  tags = {
    Name = "${var.project}-${each.value.vpc_key}-private-subnet0${each.value.idx + 1}"
  }
}

#############################################################
# One private route table per VPC. Only the local route here;
# 03-peering adds the hub <-> spoke routes.
#############################################################

resource "aws_route_table" "private" {
  for_each = var.vpcs

  vpc_id = aws_vpc.this[each.key].id

  tags = {
    Name = "${var.project}-${each.key}-private-rtb"
  }
}

resource "aws_route_table_association" "private" {
  for_each = local.subnets

  subnet_id      = aws_subnet.private[each.key].id
  route_table_id = aws_route_table.private[each.value.vpc_key].id
}
