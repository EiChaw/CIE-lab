# CIE Labs

Hands-on AWS labs using Terraform and Packer. Each lab lives in its own folder with its own README.

| Lab | Description | Tools |
|---|---|---|
| [vpc-peering-inter](./vpc-peering-inter) | Inter-region VPC peering between Tokyo (frontend) and Singapore (backend) | Terraform, HCP Terraform |
| [fake-service-packer](./fake-service-packer) | Bake fake-service into Ubuntu 24.04 AMIs with a systemd unit | Packer |
| [ssm-without-vpcendpoint](./ssm-without-vpcendpoint) | SSM Session Manager to private EC2 via NAT Gateway (no VPC endpoints) | Terraform |

## Repository structure

```text
.
├── vpc-peering-inter/
├── fake-service-packer/
└── ssm-without-vpcendpoint/
```
