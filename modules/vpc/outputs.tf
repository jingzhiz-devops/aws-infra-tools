# VPC ID
output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.eks_vpc.id
}

# VPC CIDR
output "vpc_cidr" {
  description = "VPC CIDR 网段"
  value       = aws_vpc.eks_vpc.cidr_block
}

# ID of subnet in AZ1
output "public_subnet_az1_id" {
  description = "AZ1 公共子网 ID"
  value       = aws_subnet.public_subnet_az1.id
}

# ID of subnet in AZ2
output "public_subnet_az2_id" {
  description = "AZ2 公共子网 ID"
  value       = aws_subnet.public_subnet_az2.id
}

# ID of private subnet in AZ1
output "private_subnet_az1_id" {
  description = "AZ1 私有子网 ID"
  value       = aws_subnet.private_subnet_az1.id
}

# ID of private subnet in AZ2
output "private_subnet_az2_id" {
  description = "AZ2 私有子网 ID"
  value       = aws_subnet.private_subnet_az2.id
}

# CIDR of private subnet in AZ1
output "private_subnet_az1_cidr" {
  description = "AZ1 私有子网 CIDR"
  value       = aws_subnet.private_subnet_az1.cidr_block
}

# CIDR of private subnet in AZ2
output "private_subnet_az2_cidr" {
  description = "AZ2 私有子网 CIDR"
  value       = aws_subnet.private_subnet_az2.cidr_block
}

# Internet Gateway ID
output "internet_gateway" {
  description = "Internet Gateway ID"
  value       = aws_internet_gateway.eks_internet_gateway.id
}
