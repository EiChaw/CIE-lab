packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = ">= 1.3.0"
    }
  }
}

# Ubuntu 24.04 with the snap-packaged SSM Agent removed.
# spoke1 uses this AMI and installs the agent at boot through the hub's S3 interface endpoint.
source "amazon-ebs" "ubuntu-image" {
  ami_name      = "${var.owner}-ubuntu-no-ssm-agent-{{timestamp}}"
  region        = var.aws_region
  instance_type = var.aws_instance_type
  #   ami_groups = ["all"] # makes AMI public
  tags = {
    Name = "${var.owner}-ubuntu-no-ssm-agent"
  }
  source_ami_filter {
    filters = {
      virtualization-type = "hvm"
      name                = "ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"
      root-device-type    = "ebs"
    }
    owners      = ["099720109477"] # Canonical
    most_recent = true
  }
  communicator = "ssh"
  ssh_username = "ubuntu"
}

build {
  sources = [
    "source.amazon-ebs.ubuntu-image"
  ]

  provisioner "shell" {
    inline = [
      "sleep 10",
      "sudo snap remove amazon-ssm-agent"
    ]
  }
}
