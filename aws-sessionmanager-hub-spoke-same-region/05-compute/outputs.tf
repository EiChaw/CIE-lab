output "instance_ids" {
  value = {
    spoke1 = aws_instance.spoke1.id
    spoke2 = aws_instance.spoke2.id
  }
}

output "private_ips" {
  value = {
    spoke1 = aws_instance.spoke1.private_ip
    spoke2 = aws_instance.spoke2.private_ip
  }
}

output "session_manager_commands" {
  description = "Run from your laptop (Session Manager plugin required)."
  value = {
    spoke1 = "aws ssm start-session --target ${aws_instance.spoke1.id} --region ${var.region}"
    spoke2 = "aws ssm start-session --target ${aws_instance.spoke2.id} --region ${var.region}"
  }
}

output "ssm_role_arn" {
  value = aws_iam_role.ssm_role.arn
}
