data "terraform_remote_state" "vpc" {
  backend = "local"
  config = {
    path = "${path.module}/../02-vpc/terraform.tfstate"
  }
}

locals {
  net    = data.terraform_remote_state.vpc.outputs
  spokes = toset([for k in keys(local.net.vpc_ids) : k if k != "hub"])
}

#############################################################
# Hub <-> spoke peering (same account, same region).
# Spokes are NOT peered with each other, and peering is not
# transitive, so spoke1 cannot reach spoke2 through the hub.
#############################################################

resource "aws_vpc_peering_connection" "hub_spoke" {
  for_each = local.spokes

  vpc_id      = local.net.vpc_ids["hub"]
  peer_vpc_id = local.net.vpc_ids[each.key]
  auto_accept = true

  tags = {
    Name = "${var.project}-hub-to-${each.key}-pcx"
  }
}

# Hub -> spoke: needed for return traffic from the endpoint ENIs in the hub.
resource "aws_route" "hub_to_spoke" {
  for_each = local.spokes

  route_table_id            = local.net.route_table_ids["hub"]
  destination_cidr_block    = local.net.vpc_cidrs[each.key]
  vpc_peering_connection_id = aws_vpc_peering_connection.hub_spoke[each.key].id
}

# Spoke -> hub: SSM and S3 traffic goes to the endpoint ENIs in the hub.
resource "aws_route" "spoke_to_hub" {
  for_each = local.spokes

  route_table_id            = local.net.route_table_ids[each.key]
  destination_cidr_block    = local.net.vpc_cidrs["hub"]
  vpc_peering_connection_id = aws_vpc_peering_connection.hub_spoke[each.key].id
}
