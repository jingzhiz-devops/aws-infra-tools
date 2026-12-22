# S3 bucket 名称
output "bucket_name" {
  description = "S3 bucket 名称"
  value       = aws_s3_bucket.this.bucket
}

# S3 bucket ID
output "bucket_id" {
  description = "S3 bucket ID"
  value       = aws_s3_bucket.this.id
}

# S3 bucket ARN
output "bucket_arn" {
  description = "S3 bucket ARN"
  value       = aws_s3_bucket.this.arn
}

# S3 bucket 区域域名
output "bucket_regional_domain_name" {
  description = "S3 bucket 区域域名"
  value       = aws_s3_bucket.this.bucket_regional_domain_name
}
