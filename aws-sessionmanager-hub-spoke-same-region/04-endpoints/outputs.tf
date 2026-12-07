output "vpc_endpoint_ids" {
  description = "Hub interface endpoint ID per service."
  value       = { for k, v in aws_vpc_endpoint.interface : k => v.id }
}

output "private_hosted_zones" {
  description = "Self-managed private hosted zone (name => zone ID)."
  value       = { for k, v in aws_route53_zone.service : v.name => v.zone_id }
}

output "vpc_endpoint_sg_id" {
  value = aws_security_group.vpc_endpoint_sg.id
}
