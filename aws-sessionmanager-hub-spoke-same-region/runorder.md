# Run order

All commands run from the repo root. Region: `ap-northeast-1`.

## 0. Check credentials

```bash
aws sts get-caller-identity
```

## 1. Build the AMI (once)

```bash
cd 01-ami
packer init .
packer build -var-file="variables.pkrvars.hcl" .
cd ..
```

## 2–5. Apply the stages in order

```bash
for stage in 02-vpc 03-peering 04-endpoints 05-compute; do
  (cd "$stage" && terraform init -input=false && terraform apply -auto-approve) || break
done
```

Or apply one stage at a time:

```bash
cd 02-vpc       && terraform init && terraform apply -auto-approve && cd ..
cd 03-peering   && terraform init && terraform apply -auto-approve && cd ..
cd 04-endpoints && terraform init && terraform apply -auto-approve && cd ..
cd 05-compute   && terraform init && terraform apply -auto-approve && cd ..
```

## Verify

```bash
# Both spoke instances should be "Online" after 2–3 minutes
aws ssm describe-instance-information --region ap-northeast-1 \
  --query "InstanceInformationList[].[InstanceId,PingStatus,PlatformName,IPAddress]" --output table

terraform -chdir=05-compute output session_manager_commands
aws ssm start-session --target <spoke1-instance-id> --region ap-northeast-1
```

Inside spoke1:

```bash
# Standard AWS names resolve to the hub endpoint ENIs (10.0.x.x)
getent hosts ssm.ap-northeast-1.amazonaws.com
getent hosts s3.ap-northeast-1.amazonaws.com

# Agent was installed via the hub S3 interface endpoint
sudo cat /var/log/user-data.log
systemctl status amazon-ssm-agent

# No internet
curl -m 5 https://example.com || echo "no internet (expected)"
```

Spokes are isolated from each other. spoke2's SG has no ingress and there is no spoke1↔spoke2 route, so this times out:

```bash
curl -m 5 https://<spoke2-private-ip> || echo "spoke2 unreachable (expected)"
```

If spoke1 never comes Online: EC2 console → instance → Actions → Monitor and troubleshoot → Get system log, and look for the user data DNS and download lines.

## Destroy (reverse order)

```bash
for stage in 05-compute 04-endpoints 03-peering 02-vpc; do
  (cd "$stage" && terraform destroy) || break
done
```

Then remove the Packer AMI and its snapshot:

```bash
AMI=$(aws ec2 describe-images --owners self --filters "Name=name,Values=ec-ubuntu-no-ssm-agent-*" --query "Images[0].ImageId" --output text)
SNAP=$(aws ec2 describe-images --image-ids $AMI --query "Images[0].BlockDeviceMappings[0].Ebs.SnapshotId" --output text)
aws ec2 deregister-image --image-id $AMI
aws ec2 delete-snapshot --snapshot-id $SNAP
```

If you also use the AMI in the original `aws-sessionmanager-s3-gatewayendpoint-main` lab, skip the AMI deletion.
