# CIE Labs

Hands-on AWS labs using Terraform and Packer. Each lab lives in its own folder with its own README.

| Lab | Description | Tools |
|---|---|---|
| [vpc-peering-inter](./vpc-peering-inter) | Inter-region VPC peering between Tokyo (frontend) and Singapore (backend) | Terraform, HCP Terraform |
| [fake-service-packer](./fake-service-packer) | Bake fake-service into Ubuntu 24.04 AMIs with a systemd unit | Packer |
| [ssm-without-vpcendpoint](./ssm-without-vpcendpoint) | SSM Session Manager to private EC2 via NAT Gateway (no VPC endpoints) | Terraform |
| [ssm-s3-gatewayendpoint](./ssm-s3-gatewayendpoint) | SSM Session Manager to private EC2 with no internet: SSM interface endpoints plus an S3 gateway endpoint to install the agent on a custom AMI ([diagram](https://link.excalidraw.com/l/AIuuNlh2FYz/2XIEajsitgy)) | Terraform, Packer |
| [aws-sessionmanager-hub-spoke-same-region](./aws-sessionmanager-hub-spoke-same-region) | Hub & spoke SSM Session Manager in one region (Tokyo): SSM and S3 interface endpoints only in a hub VPC, shared with two spoke VPCs over peering through self-managed Route 53 private hosted zones; no IGW, NAT, SSH or bastion | Terraform, Packer |

## Repository structure

```text
.
├── vpc-peering-inter/
├── fake-service-packer/
├── ssm-without-vpcendpoint/
├── ssm-s3-gatewayendpoint/
└── aws-sessionmanager-hub-spoke-same-region/
```
