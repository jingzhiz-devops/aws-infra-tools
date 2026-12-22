output "bucket_name" {
  description = "Terraform state 桶名称"
  value       = aws_s3_bucket.state.id
}

output "bucket_arn" {
  description = "Terraform state 桶 ARN"
  value       = aws_s3_bucket.state.arn
}

output "bootstrap_state_key" {
  description = "bootstrap 自身 state 在桶中的 key"
  value       = "aws-eks-terraform-bootstrap.tfstate"
}
