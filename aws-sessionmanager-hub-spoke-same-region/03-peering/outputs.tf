output "peering_connection_ids" {
  description = "Peering connection ID per spoke."
  value       = { for k, v in aws_vpc_peering_connection.hub_spoke : k => v.id }
}
