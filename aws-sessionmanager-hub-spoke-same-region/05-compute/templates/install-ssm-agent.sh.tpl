#!/bin/bash
# Installs the SSM Agent on an AMI that has none (01-ami).
# The spoke has no internet. s3.${region}.amazonaws.com resolves, through the
# self-managed private hosted zone, to the S3 interface endpoint in the hub VPC,
# and the traffic crosses the hub <-> spoke VPC peering.

exec > /var/log/user-data.log 2>&1

echo "$(date): Starting SSM Agent installation ..."

echo "$(date): Testing internet connectivity (expected to fail)..."
ping -c 3 -W 2 8.8.8.8 || echo "No internet connectivity"

echo "$(date): DNS check for the S3 endpoint (expect a 10.0.x.x hub address)..."
getent hosts s3.${region}.amazonaws.com || echo "DNS lookup failed"

cd /tmp
URL="https://s3.${region}.amazonaws.com/amazon-ssm-${region}/latest/debian_amd64/amazon-ssm-agent.deb"

echo "$(date): Downloading SSM Agent from $URL ..."
# Retry: the instance can boot before the peering routes or PHZ association are fully in place
for attempt in 1 2 3 4 5; do
  if wget -q -T 20 -O amazon-ssm-agent.deb "$URL"; then
    echo "$(date): Downloaded SSM Agent (attempt $attempt)"
    break
  fi
  echo "$(date): Download attempt $attempt failed, retrying in 15s"
  sleep 15
done

if [ ! -s amazon-ssm-agent.deb ]; then
  echo "$(date): Failed to download SSM Agent from S3"
  exit 1
fi

echo "$(date): Installing SSM Agent..."
dpkg -i amazon-ssm-agent.deb
systemctl enable amazon-ssm-agent
systemctl start amazon-ssm-agent
systemctl status amazon-ssm-agent --no-pager

echo "$(date): User data script completed"
