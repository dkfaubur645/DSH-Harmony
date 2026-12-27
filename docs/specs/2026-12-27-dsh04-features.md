# DSH 0.4 原生检索与任务

目标为 deepseek-ai/deepseek-harness a27af8b，上一轮 cf534d2 已适配认证、事件分页、文件地址等。本轮在原有授权和会话边界内补齐以下路径。

* 会话。侧栏现仅本地过滤。参考 packages/api/session-controller/src/types.ts 206–247 与 client/ui-workspace 的 WorkspaceBrowser，保留本地命中，增加 session/searchStream。客户端按上游顺序移除 NUL、截断到 500 UTF-16 单元且不拆开代理对，转发前裁剪空白；Gateway 先裁剪空白再按 Host 上限和 NUL 规则校验。输入使用 150ms 防抖，支持排除、包含和仅归档，展示字段、摘要和高亮。按 matches 和 done 合并去重，处理索引状态和 expanded、seen、continuation。每次“更多”把当前结果推进为已确认前缀；刷新只替换活动窗口，保留已加载页面。未完整且仍在索引时按 2 秒起步、最高 30 秒退避续查，归档集合变化会重发正文查询。归档命中通过显式恢复操作打开，不能自动取消归档。
* 文件。原手机浏览器仅逐目录 list。参考 packages/api/workspace-files/src/index.ts 384–457 和 client/ui-sidebar-files 的 search-rules，通过 workspaceFiles/search 在授权根递归查找，传递 hostId、绝对根、查询和排除项。默认不含隐藏文件、遵守忽略规则，并提供整组默认排除规则开关；三种筛选 chip 的勾选、颜色和辅助文本必须随当前状态更新，点击后用新状态发起一次查询。本期不提供逐条自定义规则及跨启动偏好。区分截断、部分结果、无结果和错误。打开目录或预览后支持返回。
* 任务。原手机只见工具历史。参考 packages/api/job-controller/src/index.ts 65–94 和 jobs/jobs/src/view.ts，在会话菜单只读打开 job/list 的首个 rows 快照。提供手动刷新、进度、终态、退出码、时间和输出量，删除过期详情，不接入终止操作或输出流，不暴露内部路径。刷新会被更新的请求或会话切换取代，迟到响应不能清除当前忙碌状态。
* 搜索和任务共享 Gateway 有限读取器，沿用已认证的 remote.mux，限时、取消及出错时释放。所有操作只接受明确的业务参数。界面换会话或退出后丢弃迟到回复，保留本地退路。遵循现有主题、系统返回和减弱动态效果。
* 用合成数据覆盖正常、空、异常、过期请求、刷新和导航，注册独立 Mock 静态及交互场景。隐藏文件、忽略规则与默认排除项必须落在当前查询范围内，便于在切换 chip 前后观察结果差异。运行 QA、三产品构建、隔离 Host 验证，设备证据另记。
