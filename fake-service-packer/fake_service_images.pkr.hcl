packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = "~> 1.3"
    }
  }
}

locals {
  timestamp = formatdate("YYYYMMDD-hhmmss", timestamp())
}

################################################################################
# One shared source. Every service AMI starts from the same Ubuntu 24.04 base.
# The 3 "source" blocks inside build {} below override name/region/tags per
# service, so each AMI is built directly in the region where it runs
# (var.services[*].region). No cross-region copy.
#
# Each build region needs a default VPC (or set vpc_id/subnet_id) so Packer can
# launch its temporary build instance with a public IP.
################################################################################
source "amazon-ebs" "fake-service-ubuntu" {
  instance_type = var.aws_instance_type
  ssh_username  = "ubuntu"
  communicator  = "ssh"

  source_ami_filter {
    filters = {
      name                = "ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"
      virtualization-type = "hvm"
      root-device-type    = "ebs"
    }
    owners      = ["099720109477"] # Canonical
    most_recent = true
  }

  # IMDSv2 only, on the build instance and on instances launched from the AMI
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  imds_support = "v2.0"

  launch_block_device_mappings {
    device_name           = "/dev/sda1"
    volume_size           = 8
    volume_type           = "gp3"
    delete_on_termination = true
  }

  run_tags = {
    Name = "packer-builder-fake-service"
  }
}

build {
  name = "fake-service"

  # --- customer-profile (runs in Singapore) ---------------------------------
  source "amazon-ebs.fake-service-ubuntu" {
    name     = "customer-profile"
    region   = var.services["customer-profile"].region
    ami_name = "${var.owner}-fake-service-customer-profile-${local.timestamp}"
    tags = merge(var.common_tags, {
      Name    = "${var.owner}-fake-service-customer-profile"
      Service = "customer-profile"
      Version = var.fake_service_version
    })
  }

  # --- account (runs in Tokyo) -------------------------------------------------
  source "amazon-ebs.fake-service-ubuntu" {
    name     = "account"
    region   = var.services["account"].region
    ami_name = "${var.owner}-fake-service-account-${local.timestamp}"
    tags = merge(var.common_tags, {
      Name    = "${var.owner}-fake-service-account"
      Service = "account"
      Version = var.fake_service_version
    })
  }

  # --- statement (runs in Tokyo) -----------------------------------------------
  source "amazon-ebs.fake-service-ubuntu" {
    name     = "statement"
    region   = var.services["statement"].region
    ami_name = "${var.owner}-fake-service-statement-${local.timestamp}"
    tags = merge(var.common_tags, {
      Name    = "${var.owner}-fake-service-statement"
      Service = "statement"
      Version = var.fake_service_version
    })
  }

  # systemd unit is identical for all 3 services; per-service settings live in
  # /etc/fake-service/fake-service.env (written by the install script).
  provisioner "file" {
    source      = "${path.root}/files/fake-service.service"
    destination = "/tmp/fake-service.service"
  }

  provisioner "shell" {
    script          = "${path.root}/scripts/install-fake-service.sh"
    execute_command = "chmod +x {{ .Path }}; sudo {{ .Vars }} bash '{{ .Path }}'"
    environment_vars = [
      "FAKE_SERVICE_VERSION=${var.fake_service_version}",
      "SERVICE_NAME=${var.services[source.name].display_name}",
      "SERVICE_MESSAGE=${var.services[source.name].message}",
      "LISTEN_PORT=${var.services[source.name].port}",
      "UPSTREAM_URIS=${var.services[source.name].upstream_uris}",
    ]
  }

  # Writes AMI IDs per service/region to manifest.json (handy for Terraform)
  post-processor "manifest" {
    output     = "${path.root}/manifest.json"
    strip_path = true
    custom_data = {
      service = source.name
    }
  }
}
