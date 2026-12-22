terraform {
  # 部分配置（partial backend）：bucket / key / region 由环境级 backend.hcl 传入，
  # 实现多环境 / 多区域 state 隔离：
  #   terraform init -backend-config=envs/prod/usa/backend.hcl
  #   terraform init -backend-config=envs/prod/jp/backend.hcl -reconfigure
  #   terraform init -backend-config=envs/dev/backend.hcl -reconfigure
  #
  # 使用 S3 原生状态锁（Terraform >= 1.11，锁文件为 <key>.tflock），替代已弃用的 DynamoDB 锁。
  # 注意：执行端 IAM 需要对该 .tflock 对象具备 s3:GetObject / s3:PutObject / s3:DeleteObject，
  # 且 S3 bucket 建议开启版本控制以便状态恢复。
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
}
