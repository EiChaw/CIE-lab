output "region" {
  value = var.region
}

output "vpc_ids" {
  description = "VPC ID per key (hub, spoke1, spoke2)."
  value       = { for k, v in aws_vpc.this : k => v.id }
}

output "vpc_cidrs" {
  description = "VPC CIDR per key."
  value       = { for k, v in aws_vpc.this : k => v.cidr_block }
}

output "subnet_ids" {
  description = "Private subnet IDs per VPC key, in AZ order."
  value = {
    for vpc_key, vpc in var.vpcs : vpc_key => [
      for idx in range(length(vpc.private_subnets)) : aws_subnet.private["${vpc_key}-${idx}"].id
    ]
  }
}

output "route_table_ids" {
  description = "Private route table ID per VPC key."
  value       = { for k, v in aws_route_table.private : k => v.id }
}
