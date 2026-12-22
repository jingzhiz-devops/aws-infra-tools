# 生产环境 - 日本区域（ap-northeast-1 / Tokyo）
# 独立 state key；bucket 及 region 为存放 state 的 S3 bucket 所在区域（与集群区域无关）
bucket = "terraformstates3bucket"
key    = "aws-eks-terraform-jp.tfstate"
region = "us-west-2"
