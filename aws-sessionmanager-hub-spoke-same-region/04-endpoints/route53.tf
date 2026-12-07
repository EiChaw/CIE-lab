#############################################################
# Self-managed private hosted zones, one per service, e.g.
#   ssm.ap-northeast-1.amazonaws.com
#   s3.ap-northeast-1.amazonaws.com
# Each is associated with the hub and every spoke, so the
# standard AWS hostnames resolve to the hub endpoint ENIs
# from any VPC.
#############################################################

resource "aws_route53_zone" "service" {
  for_each = toset(var.interface_services)

  name    = "${each.key}.${var.region}.amazonaws.com"
  comment = "${var.project}: ${each.key} -> hub interface endpoint"

  dynamic "vpc" {
    for_each = local.net.vpc_ids
    content {
      vpc_id = vpc.value
    }
  }

  tags = {
    Name = "${var.project}-${each.key}-phz"
  }
}

# Zone apex -> endpoint regional DNS name (dns_entry[0] is the regional, non-AZ name)
resource "aws_route53_record" "apex" {
  for_each = toset(var.interface_services)

  zone_id = aws_route53_zone.service[each.key].zone_id
  name    = aws_route53_zone.service[each.key].name
  type    = "A"

  alias {
    name                   = aws_vpc_endpoint.interface[each.key].dns_entry[0].dns_name
    zone_id                = aws_vpc_endpoint.interface[each.key].dns_entry[0].hosted_zone_id
    evaluate_target_health = false
  }
}

# S3 virtual-hosted-style URLs (<bucket>.s3.<region>.amazonaws.com) need a wildcard.
# The SSM Agent download uses path style, which the apex record covers.
resource "aws_route53_record" "s3_wildcard" {
  count = contains(var.interface_services, "s3") ? 1 : 0

  zone_id = aws_route53_zone.service["s3"].zone_id
  name    = "*.${aws_route53_zone.service["s3"].name}"
  type    = "A"

  alias {
    name                   = aws_vpc_endpoint.interface["s3"].dns_entry[0].dns_name
    zone_id                = aws_vpc_endpoint.interface["s3"].dns_entry[0].hosted_zone_id
    evaluate_target_health = false
  }
}
