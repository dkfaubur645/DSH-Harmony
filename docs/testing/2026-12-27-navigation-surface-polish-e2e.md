# 导航、键盘与长列表真机验收

2026-12-27 · HBN-AL80 · API 26 · 竖屏 · 默认字号 · Mock Release
SHA-256 `C66722FD1F6D8535EE67FBB777D81BBAC54E39B2B9EF85A8CB0535D2F3827F26`。

| ID | 场景 | 通过条件与实测结果 | 结果 |
| --- | --- | --- | --- |
| NAV-POLISH-01 | 侧栏打开搜索 | 两种主题自动聚焦，空态提示可见。常规列表、工作区管理和设置均不在布局树中 | Passed |
| NAV-POLISH-02 | 输入、筛选、清空 | 本地结果和归档恢复可用，点击清除后仍聚焦并恢复空态。无结果、索引构建中、不可用和重试共计 5 个场景 × 2 个主题 | Passed |
| NAV-POLISH-03 | 关闭搜索 | 搜索框移除，键盘收起，设置恢复到打开前的 [40,2602][1044,2751] px | Passed |
| NAV-POLISH-04 | 重命名、选择工作区 | 两种主题实测，重命名弹出键盘后保存键仍在 [54,479][1206,628] px。返回收起键盘并可退出。选择器返回正常。深色下新建、切换工作区前后分别滚动检查两个分组 | Passed |
| NAV-POLISH-05 | 插件长构建清单 | 两种主题实测，48 项模拟清单向上滚动后标题不动。确认按钮完整进入 [54,350][1206,2750] px 视口，按钮边界为 [95,2506][1165,2655] px。点击模拟授权后返回插件列表 | Passed |

## 证据与复测

在 `artifacts/device-e2e/navigation-20261227-final/` 下核对同一 HAP 的三个清单。

| 驱动（scripts/） | 本地清单 |
| --- | --- |
| device-ui-session-search-e2e.ps1 | `session-search-rerun-20261227142550/session-search-20261227-222550/manifest.json` |
| device-ui-workspace-scope-e2e.ps1 | `workspace-scope-rerun-20261227143048/sidebar-workspace-scope/manifest.json` |
| device-ui-navigation-e2e.ps1 | `navigation/navigation-20261227-215907/manifest.json` |

搜索浅色场景开启减弱动效。设备切换页面时曾返回空布局，驱动现已增加有界等待，并以同一 HAP 重新运行通过。
普通浏览时侧栏使用虚拟列表，首尾工作区要在两个视口分别检查。
新会话实际路径为选择工作区后直接创建或复用。旧表单没有入口，未标记为真机通过。
以上仅覆盖合成场景，未在真实 Host 上安装插件，未覆盖横屏、最大字号、API 23、排队编辑和模型选择。
