terraform {
  # 部分配置（partial backend）：bucket / key / region 由 bootstrap/backend.hcl 传入。
  # state 存放在被管理的同一个桶中（独立 key），并用 use_lockfile 做原生锁。
  # 全新账号首次引导时，可先手工创建桶，再 init + import；详见 README「bootstrap/」章节。
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
}
