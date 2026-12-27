# Community 自签安装与受限 Passkey 权限

## 背景

GitHub issue #1 中，普通开发者使用 AGC 调试证书重签
`DSH-Harmony-0.4.10-community-arm64.hap` 后无法安装。系统返回
`9568289 install failed due to grant request permissions failed`，受限权限为
`ohos.permission.ACCESS_FIDO2_ONLINEAUTH`。

`community` 是面向自签与自装的社区构建。普通调试证书不能授予该 ACL，因此
社区产物不能默认声明它。Passkey 登录仍需要可验证的真实构建路径，不能通过
删除能力名称来假装支持。

## 验收标准

- `community`（底层 `default`）、`store` 与 `mock` 的模块清单只声明
  `ohos.permission.INTERNET` 和
  `ohos.permission.KEEP_BACKGROUND_RUNNING`。
- 显式 `passkey` 产品保留
  `ohos.permission.ACCESS_FIDO2_ONLINEAUTH`，并继续使用相同的应用身份与
  `default` 签名路径，便于覆盖升级并保留数据。
- `community`、`store` 与 `mock` 的 `ProductCapabilities.supportsPasskey`
  为 `false`，保存过的 Passkey 选择会回落到原生登录。
- `passkey` 的 `supportsPasskey` 为 `true`，Passkey 选项与实际权限一致。
- `store` 仍不声明 FIDO2，并保持 `supportsStoreReview = true` 的商店审查
  路径。其他产品不获得商店审查入口。
- 构建脚本只为 `store` 与 `passkey` 临时替换主模块清单，并在成功或失败后
  按字节恢复。构建前的产品变体验证必须检查清单、能力与 `finally` 恢复。
- 文档给出 `community`、`passkey`、`store` 与 `mock` 的构建命令，并说明
  `passkey` 需要签名 Profile 已批准 FIDO2 ACL。
- 真机安装与登录选项验证必须使用对应新 HAP。没有当前设备证据时保持
  Pending，不以静态检查或旧产物截图替代。
