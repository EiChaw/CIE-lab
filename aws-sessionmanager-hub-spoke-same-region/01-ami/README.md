# 01-ami: Ubuntu 24.04 without the SSM Agent

Builds `ec-ubuntu-no-ssm-agent-<timestamp>` in ap-northeast-1. It starts from the latest Canonical Ubuntu 24.04 image and runs `sudo snap remove amazon-ssm-agent`.

`05-compute` launches the spoke1 instance from this AMI. Its user data downloads the agent from `https://s3.ap-northeast-1.amazonaws.com/amazon-ssm-ap-northeast-1/...`. Inside the spoke that name resolves, through the self-managed private hosted zone from `04-endpoints`, to the S3 **interface** endpoint in the hub VPC.

Packer builds in your default VPC, so the build instance needs a public IP. The lab VPCs have no internet access.

```bash
packer init .
packer build -var-file="variables.pkrvars.hcl" .
```
