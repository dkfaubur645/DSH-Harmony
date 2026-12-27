# AppGallery 发布与自签打包

本文记录 AppGallery 上传所需的 HarmonyOS 应用包（`.app`）打包步骤，以及
`community` 自签自装、显式 `passkey` 构建和旧版受限权限问题的处理方式。

## 产品权限策略

`ohos.permission.ACCESS_FIDO2_ONLINEAUTH` 是受限 ACL 权限，普通调试证书
不能授予。使用普通开发者证书重签却仍声明该权限时，设备会以 `9568289`
拒绝安装。因此权限按产品严格分离：

| 产品 | 模块清单 | 权限 | Passkey |
| --- | --- | --- | --- |
| `community` / `default` | 主清单 | `INTERNET`、`KEEP_BACKGROUND_RUNNING` | 不启用 |
| `store` | `variants/store/module.json5` | `INTERNET`、`KEEP_BACKGROUND_RUNNING` | 不启用 |
| `mock` | 主清单 | `INTERNET`、`KEEP_BACKGROUND_RUNNING` | 不启用 |
| `passkey` | `variants/passkey/module.json5` | 额外包含 `ACCESS_FIDO2_ONLINEAUTH` | 启用 |

面向普通自签、自装和社区发布的产物使用 `community`，不请求 FIDO2。
需要真实 Passkey 登录时显式构建 `passkey`，并且签名 Profile 必须已经由
开发者帐号取得该 ACL：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts/build-harmony.ps1 `
  -DevEcoHome "$env:LOCALAPPDATA\Programs\Huawei\DevEcoStudio-26.0.0" `
  -Product passkey -BuildMode release
```

`passkey` 继续使用与社区构建相同的 bundle name 和 `default` 签名路径，可在
证书与 Profile 一致时覆盖升级并保留数据。已有本机
`harmony/build-profile.json5` 需要合并
`harmony/build-profile.example.json5` 新增的 `passkey` product 与 target。

## 前置条件

| 项 | 要求 |
| --- | --- |
| DevEco Studio | 26.0.0 或更高，含 HarmonyOS SDK API 26 |
| 签名材料 | `~/.ohos/config/` 下的 `dsh-harmony-release.cer` / `.p7b` / `.p12` |
| 构建配置 | `harmony/build-profile.json5` 中的 `store` signingConfig |
| 发布 Profile | 与 AppGallery 后台登记的证书一致，且权限清单覆盖 HAP 声明的权限 |

`harmony/build-profile.json5` 被 `.gitignore` 忽略，属于本机私有配置。
若文件缺失，`scripts/build-harmony.ps1` 会从
`harmony/build-profile.example.json5` 复制一份（不含签名材料），
此时需要手工补回 `store` 签名配置。

## 一条命令打包

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts/build-harmony.ps1 `
  -DevEcoHome "$env:LOCALAPPDATA\Programs\Huawei\DevEcoStudio-26.0.0" `
  -Product store -BuildMode release -AssembleApp
```

产物：

```
harmony/build/outputs/store/harmony-store-signed.app     ← 上传 AppGallery
harmony/build/outputs/store/harmony-store-unsigned.app
```

`-AssembleApp` 走 hvigor 的 `assembleApp` 任务：打包全部模块、
生成 `pack.info` / `pac.json`，并用产品的 `signingConfig` 对整包签名。
构建成功后脚本会自动执行 `scripts/verify-store-bundle.mjs` 校验权限与版本，
失败则中止（防止 7014）。

## 脚本做了什么

`scripts/build-harmony.ps1` 在构建前后自动处理这些易错点：

1. **变体清单替换** —— `-Product store` 时把
   `harmony/variants/store/module.json5` 复制到
   `harmony/entry/src/main/module.json5`。`-Product passkey` 则临时换入
   `harmony/variants/passkey/module.json5`。两者都在构建成功或失败后按字节
   还原。`community`、`default` 与 `mock` 直接使用不声明 FIDO2 的主清单。
2. **产品契约门禁** —— 先运行
   `scripts/verify-harmony-product-variants.mjs`，校验各清单的精确权限集合、
   Passkey 能力、商店审查隔离、target 映射和构建脚本的恢复逻辑。
3. **应用名替换** —— 从 `entry/src/<capability>/ProductCapabilities.ets`
   读取 `appDisplayName`，写入 `AppScope/resources/base/element/string.json`，
   构建结束还原。
4. **环境准备** —— 设置 `NODE_HOME` / `JAVA_HOME` / `DEVECO_SDK_HOME` 与 `PATH`，
   执行 `ohpm install`。
5. **覆盖率门禁** —— 先跑 `scripts/verify-mock-coverage.mjs`，失败即中止。

## 上传前检查清单

### 1. 权限与 Profile 一致（错误码 7014）

自动校验（构建时已执行，可单独复跑）：

```powershell
node scripts/verify-store-bundle.mjs
```

期望输出：

```
Store bundle checks passed: 2 permission(s), version 0.4.10 (31)
  permissions: ohos.permission.INTERNET, ohos.permission.KEEP_BACKGROUND_RUNNING
```

脚本会拒绝：出现 `ACCESS_FIDO2_ONLINEAUTH`（变体清单未替换）、
出现 Profile 未批准的其它权限、缺少必需权限、`pack.info` 版本或 bundleType 异常。

手工核对方式：

AppGallery 上传时报 `7014 软件包内配置的权限与 Profile 申请的权限不一致`，
表示 HAP 声明的权限超出了发布 Profile 已批准的范围。

验证 HAP 实际权限：

```powershell
# .app 是 zip；取出其中的 HAP 再解压读 module.json
$tmp = Join-Path $env:TEMP 'release-check'
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
Copy-Item harmony/build/outputs/store/harmony-store-signed.app (Join-Path $tmp 'a.zip')
Expand-Archive (Join-Path $tmp 'a.zip') -DestinationPath (Join-Path $tmp 'app')
Copy-Item (Join-Path $tmp 'app/entry-store.hap') (Join-Path $tmp 'h.zip')
Expand-Archive (Join-Path $tmp 'h.zip') -DestinationPath (Join-Path $tmp 'hap')
(Get-Content (Join-Path $tmp 'hap/module.json') -Raw | ConvertFrom-Json).module.requestPermissions.name
```

store 变体的期望输出**只有两项**：

```
ohos.permission.INTERNET
ohos.permission.KEEP_BACKGROUND_RUNNING
```

出现 `ohos.permission.ACCESS_FIDO2_ONLINEAUTH` 说明变体清单没有替换成功 ——
通常是因为绕过 `build-harmony.ps1` 直接调用了 hvigor。

### 2. 签名验证

```powershell
$ide = "$env:LOCALAPPDATA\Programs\Huawei\DevEcoStudio-26.0.0"
& "$ide/jbr/bin/java.exe" -jar "$ide/sdk/default/openharmony/toolchains/lib/hap-sign-tool.jar" `
  verify-app `
  -inFile harmony/build/outputs/store/harmony-store-signed.app `
  -outCertChain .artifacts/release-cert.cer `
  -outProfile .artifacts/release-profile.p7b
```

期望最后一行 `verify-app success`。

### 3. 版本号

`harmony/AppScope/app.json5`：

```json5
"versionCode": 31,      // 必须大于 AppGallery 上已有版本的 versionCode
"versionName": "0.4.10",
```

### 4. 包元数据

`pack.info` 应显示 `"releaseType": "Release"`、正确的 `bundleName`
与 `apiVersion`。

## 自定义包名与无 DevEco Studio 自签

### 编译前指定 bundleName

正式产物默认使用已经登记在 AGC 的
`io.github.stlin256.dshharmony`。其他人无法为这个包名申请签名，只能使用
自己在 AGC 登记的包名。`bundleName` 会在 ArkTS 编译时写入
`ets/modules.abc` 的 `EntryAbility` 记录，因此必须在编译前确定；构建完成后
只修改 `module.json`、`pack.info` 或直接替换 `.abc` 中的字符串都不可靠，
也不能由重签改变已经编译进去的包名。

`scripts/build-harmony.ps1` 支持在编译期间临时切换包名：

```powershell
.\scripts\build-harmony.ps1 `
  -DevEcoHome "$env:LOCALAPPDATA\Programs\Huawei\DevEcoStudio-26.0.0" `
  -Product community -BuildMode release `
  -BundleName io.github.example.dshharmony

.\scripts\build-harmony.ps1 `
  -DevEcoHome "$env:LOCALAPPDATA\Programs\Huawei\DevEcoStudio-26.0.0" `
  -Product store -BuildMode release `
  -BundleName io.github.example.dshharmony -AssembleApp
```

`-BundleName` 适用于 `community`、`default`、`passkey`、`store` 和 `mock`
产品，也适用于 debug、release、HAP 与 `.app` 构建。脚本会在编译前临时更新
`harmony/AppScope/app.json5`，并更新本机 `harmony/build-profile.json5` 中
已有的 product `bundleName`，随后在成功、异常或测试失败时按原始字节恢复
这两个文件。不要同时启动多个构建，以免共享源文件被另一个进程恢复。

如果本机 `harmony/build-profile.json5` 里的 `signingConfigs` 仍是为
`io.github.stlin256.dshharmony` 申请的 Profile，Hvigor 会在 `SignHap` 阶段
报告 bundleName 与生成的 SigningConfigs 不一致。请为自己登记的包名申请
Profile 和证书并配置对应的 `signingConfigs`；或者先清空 `signingConfigs`
并移除各 product 的 `signingConfig`，生成未签名 HAP 后再按下一节使用
`hap-sign-tool` 签名。原项目的签名 Profile 不能用于新包名。

包名必须是 7–128 个 ASCII 字节的反向域名，至少包含三段；每一段必须以字母
或数字开头和结尾，段内允许字母、数字和下划线。例如
`io.github.example.dshharmony`。构建后的应用从实际安装的
`BundleInfo.name` 读取自己的包名，后台任务通知也会指向同一个
`EntryAbility`。

可用以下回归检查验证包名格式、带引号与不带引号的 product `bundleName`
替换，以及成功或失败后的逐字节恢复：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts/verify-custom-bundle.ps1
```

### 没有 DevEco Studio 界面时自签

没有 DevEco Studio 界面不等于可以直接给任意 HAP 换包名。如果你手上只有
按 `io.github.stlin256.dshharmony` 编译好的发布 HAP，必须先用上面的构建命令
（可在有 SDK/hvigor 的命令行环境或 CI 中执行）或等价源码构建流程得到自己
包名的 HAP。也可以请构建方提供按你的包名编译的产物。之后只使用独立的
`hap-sign-tool.jar` 和 JDK 完成签名，不需要打开 DevEco Studio 图形界面。

1. 从应用管理员获取调试或发布 `.p7b` Profile、应用证书链 `.cer`、自己的
   `.p12` 密钥库和 key alias。所有私钥、密钥库密码和 Profile 都放在仓库
   之外，不要写入命令脚本或提交到 Git。
2. 确认最终 HAP 的 `module.json` 权限没有超出 Profile。调试证书不能授予
   受限权限，例如 `ohos.permission.ACCESS_FIDO2_ONLINEAUTH`。当前源码应直接
   使用 `-Product community` 构建，不要从新版主清单或 `passkey` 变体中手工
   删除权限来冒充另一产品；只有无法重新编译的旧版发布 HAP 才适用下一节的
   同包名元数据处理。重签不能绕过 Profile 的权限校验。
3. 检查应用证书链顺序。`hap-sign-tool` 的 `-appCertFile` 需要叶证书在前，
   即 `leaf → intermediate → root`（三级证书在前、根证书在后）。AGC 导出的
   `.cer` 可能是相反顺序，喂给工具前应重排 PEM 证书块并保留完整链。
4. 使用 SDK 自带的签名工具签名。`-signCode 1` 为 HarmonyOS 7 要求，用于给
   `ets/modules.abc` 等代码文件生成代码签名。`-pwdInputMode 1` 改为交互式
   输入密钥库和 key 密码，避免把密码留在命令历史或脚本里。

```powershell
$toolchain = '<path-to-openharmony-sdk>/default/openharmony/toolchains'
$java = '<path-to-jdk>/bin/java.exe'

& $java -jar "$toolchain/lib/hap-sign-tool.jar" sign-app `
  -mode localSign `
  -keyAlias '<key-alias>' `
  -appCertFile '<leaf-intermediate-root.cer>' `
  -profileFile '<profile.p7b>' `
  -inFile '<compiled-custom-bundle.hap>' `
  -outFile '<signed-custom-bundle.hap>' `
  -signAlg SHA256withECDSA `
  -keystoreFile '<keystore.p12>' `
  -compatibleVersion 23 `
  -signCode 1 `
  -pwdInputMode 1
```

签名后可独立验证证书链和 Profile：

```powershell
& $java -jar "$toolchain/lib/hap-sign-tool.jar" verify-app `
  -inFile '<signed-custom-bundle.hap>' `
  -outCertChain '<verified-chain.cer>' `
  -outProfile '<verified-profile.p7b>'
```

期望输出 `verify-app success`，再用 `hdc install -r <signed-custom-bundle.hap>`
安装。调试 Profile 的设备 UDID、证书链和包名必须匹配，否则系统仍会拒绝安装。

### 手工重打包 HAP 的 ZIP 限制

本节只适用于在**同一个已编译包名**下处理元数据（例如移除受限权限）。它不能
修正 `bundleName`，因为 `ets/modules.abc` 的本地记录已经按旧包名生成。

如果必须手工解开并重新打包 HAP，需要保持 HAP 的 ZIP 布局，否则即使
`module.json` 正确，系统解包也会报
`Entry data not consistent for ets/modules.abc, result=4`：

- 归档内所有条目保持 `STORED`（压缩方法 0），不要重新压缩 `.abc` 或资源。
- 不要写入显式目录条目。
- 本地文件头直接写 CRC-32 和压缩/未压缩大小，不要使用 data descriptor
  （通用压缩工具的默认流式写入可能启用它）。
- 保留 `.pages.info`、`module.json`、`pack.info`、`ets/modules.abc` 及原有
  资源目录，不要遗漏隐藏文件。

`Compress-Archive`、常见 7z 默认参数和图形压缩软件常会压缩条目、添加目录
记录或写入 data descriptor。优先使用构建脚本重新构建；如果只能手工重打包，
请用能显式控制 ZIP 本地头的工具，并在安装前重新运行
`hap-sign-tool verify-app`。

## 商店宣传图

AppGallery 详情页的截图必须显示**商店产品名 DSH Mobile**，而社区版显示名是
DSH Harmony。store 变体出于安全考虑关闭了确定性展示夹具
(`supportsMockFixtures = false`)，因此宣传图用 mock 变体渲染，但构建时把
显示名临时替换为商店名。

仓库里保留两套宣传图，**夹具内容完全相同**，只有海报品牌名与应用内显示名不同：

| 用途 | 目录 | 品牌名 |
| --- | --- | --- |
| GitHub README | `artifacts/readme-screenshots/` | DSH Harmony |
| AppGallery 上架 | `artifacts/store-screenshots/` | DSH Mobile |

一条命令重新生成（默认按商店名渲染，输出到 `artifacts/store-screenshots`）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts/capture-store-screenshots.ps1 `
  -DevEcoHome "$env:LOCALAPPDATA\Programs\Huawei\DevEcoStudio-26.0.0" `
  -Device <设备序列号>
```

社区版宣传图同一条命令，只改品牌与输出目录：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File scripts/capture-store-screenshots.ps1 `
  -DevEcoHome "$env:LOCALAPPDATA\Programs\Huawei\DevEcoStudio-26.0.0" `
  -Device <设备序列号> `
  -OutputDir artifacts/readme-screenshots `
  -Brand 'DSH Harmony'
```

README 只引用 `artifacts/readme-screenshots/`；商店包只上传
`artifacts/store-screenshots/final/appgallery-*/**`。两套必须是同一次夹具内容，
否则同一功能在两个渠道的展示会不一致。

脚本自动完成：

1. 从 `entry/src/store/ProductCapabilities.ets` 读取 `appDisplayName`；
2. 临时写入 `entry/src/mock/ProductCapabilities.ets`，构建 mock Release 包；
3. 构建结束按字节还原 mock 能力文件（构建失败也会还原）；
4. 安装并逐场景截图（hdc `uitest screenCap`，不依赖 devecocli），每个场景
   先执行 `bm clean -d/-c` 清空应用数据——持久化的会话/转录缓存会遮蔽确定性
   夹具，不清空会截到上一次运行的旧内容；
5. 合成 1080x1920 / 1920x1080 两套图，品牌名由 `--brand` 传入；
6. 写出 `manifest.json`，含 `displayName` 与 HAP 哈希。

产物目录（绝对路径）：

```
C:\Users\<user>\Documents\projects\dsh-harmony\artifacts\store-screenshots\final
```

- `final\appgallery-portrait\` —— 竖屏 1080x1920（AppGallery 上传用）
- `final\appgallery-landscape\` —— 横屏 1920x1080
- 根目录另含每张图的两种尺寸成品与配对图

`compose-store-screenshots.py` 的品牌名可用 `--brand` / `--tagline` 覆盖，
默认即 `DSH Mobile` / `DeepSeek Harness - HarmonyOS`。

## 归档发布包

```powershell
New-Item -ItemType Directory -Force -Path artifacts/release | Out-Null
Copy-Item harmony/build/outputs/store/harmony-store-signed.app `
  artifacts/release/dsh-mobile-<version>-store-release.app
Get-FileHash -Algorithm SHA256 artifacts/release/dsh-mobile-<version>-store-release.app
```

`artifacts/release/` 已在 `.gitignore` 中，发布包不入库。

## 常见问题

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `7014` 权限不一致 | HAP 含 Profile 未批准的权限 | 用 `build-harmony.ps1 -Product store` 构建；核对 `requestPermissions` |
| `9568289` 安装失败 | Profile 无法授予清单中的受限权限，常见于 `ACCESS_FIDO2_ONLINEAUTH` | 普通自签与自装使用 `-Product community`；只有已获批 FIDO2 ACL 的 Profile 才用 `-Product passkey` |
| `9568322` 签名不受信任 | 用发布证书侧载到设备 | 发布包只能上传 AppGallery；本机测试改用调试签名构建 |
| `devecocli not recognized` | 旧版脚本依赖 `devecocli` | 已改为直接调用 hvigor `assembleApp` |
| 构建后主清单被改 | 脚本异常中断 | 检查 `git status harmony/entry/src/main/module.json5`，必要时 `git checkout` |
| 应用名不对 | 能力文件缺少 `appDisplayName` | 检查 `entry/src/store/ProductCapabilities.ets` |

## 相关文件

| 文件 | 作用 |
| --- | --- |
| `scripts/build-harmony.ps1` | 构建入口，处理变体替换与签名 |
| `scripts/build-harmony-bundle.ps1` | 自定义包名的事务替换与逐字节恢复 |
| `scripts/verify-custom-bundle.ps1` | 自定义包名与恢复契约的自动检查 |
| `scripts/verify-store-bundle.mjs` | 发布包权限/版本校验（构建时自动执行） |
| `harmony/build-profile.json5` | 产品与签名配置（本机私有） |
| `harmony/build-profile.example.json5` | 无签名材料的模板 |
| `harmony/variants/store/module.json5` | store 变体模块清单 |
| `harmony/variants/passkey/module.json5` | 显式申请 FIDO2 ACL 的 Passkey 变体清单 |
| `harmony/entry/src/store/ProductCapabilities.ets` | 商店变体能力与显示名 |
| `harmony/entry/src/passkey/ProductCapabilities.ets` | Passkey 变体能力与显示名 |
| `harmony/AppScope/app.json5` | 版本号 |
