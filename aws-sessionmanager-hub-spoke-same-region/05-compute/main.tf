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
# AMIs
#############################################################

# spoke1: custom Ubuntu 24.04 without the SSM Agent (built in 01-ami)
data "aws_ami" "no_ssm_agent" {
  most_recent = true
  owners      = ["self"]

  filter {
    name   = "name"
    values = [var.custom_ami_name_filter]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

# spoke2: stock Canonical Ubuntu 24.04 (SSM Agent preinstalled as a snap)
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

#############################################################
# Security group per spoke: no ingress, HTTPS out to the hub only
# (the SSM and S3 endpoint ENIs live in the hub CIDR).
#############################################################

resource "aws_security_group" "instance" {
  for_each = local.spokes

  name        = "${var.project}-${each.key}-instance-sg"
  description = "${each.key} instances: no ingress, HTTPS to hub endpoints"
  vpc_id      = local.net.vpc_ids[each.key]

  tags = {
    Name = "${var.project}-${each.key}-instance-sg"
  }
}

resource "aws_vpc_security_group_egress_rule" "https_to_hub" {
  for_each = local.spokes

  security_group_id = aws_security_group.instance[each.key].id
  cidr_ipv4         = local.net.vpc_cidrs["hub"]
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
  description       = "HTTPS to hub interface endpoints (SSM + S3)"
}

#############################################################
# Instances
#############################################################

resource "aws_instance" "spoke1" {
  ami                    = data.aws_ami.no_ssm_agent.id
  instance_type          = var.instance_type
  subnet_id              = local.net.subnet_ids["spoke1"][0]
  iam_instance_profile   = aws_iam_instance_profile.ssm_profile.name
  vpc_security_group_ids = [aws_security_group.instance["spoke1"].id]

  # User data only runs on first boot, so relaunch the instance when the script changes
  user_data_replace_on_change = true
  user_data = templatefile("${path.module}/templates/install-ssm-agent.sh.tpl", {
    region = var.region
  })

  metadata_options {
    http_tokens = "required"
  }

  tags = {
    Name = "${var.project}-spoke1-instance"
  }
}

resource "aws_instance" "spoke2" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = local.net.subnet_ids["spoke2"][0]
  iam_instance_profile   = aws_iam_instance_profile.ssm_profile.name
  vpc_security_group_ids = [aws_security_group.instance["spoke2"].id]

  metadata_options {
    http_tokens = "required"
  }

  tags = {
    Name = "${var.project}-spoke2-instance"
  }
}
