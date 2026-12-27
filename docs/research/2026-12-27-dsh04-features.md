# DSH 0.4 手机端能力对照

对照旧参照 fcc0ad4621 与 [官方 dsh-v0.4.0-rc.1](https://github.com/deepseek-ai/deepseek-harness/tree/a27af8b2726eccfcbdbffc1c79b5100248bb81bc)，核查 packages/api 下 session-controller、workspace-controller、workspace-files、job-controller、terminal-controller、settings-controller、gateway、remote-access 和 remotes 的 src/index.ts 远程方法，再跟进对应类型、官方 UI 和 Harmony 端调用。此表聚焦上述入口的差异，同名方法仍需分别核对参数和行为。

| 领域 | 官方变化及依据 | 手机端处理 |
|---|---|---|
| 历史与队列 | session-controller 的 page 改为 events，增加 resumeQueue | cf534d2 已覆盖。保留固定游标与显式恢复 |
| 模型 | session-controller 不再注册 modelCatalog 和 initializeDefaultModel。settings-controller/src/models.ts 提供 models/catalog | cf534d2 已使用模型目录和会话选择投影 |
| 会话检索 | search 被 searchStream 取代。session-controller/src/types.ts 的 matches 携带标题、片段、UTF-16 区间，done 区分索引可用性、完整性和更多结果 | 本轮增加正文检索和归档范围。手机每页聚合一个有界结果窗口，保留本地搜索，支持连续更多、保留前缀的刷新、索引退避续查和归档集合变化重查。无索引和无命中分开提示 |
| 文件检索 | workspace-files/src/index.ts 新增 search。list 仍会截断，未提供翻页游标；客户端 search-rules 支持逐条规则 | 本轮使用授权目录的独立搜索，结果相对该目录解析。遵循默认排除规则并提供整组开关，区分结果超限和部分目录未扫描；逐条规则编辑暂不接入 |
| 后台任务 | job-controller 两版均有 list、follow、kill。list 是持续输出整组可见行的流，follow 是按字节读取单项输出 | 本轮补齐只读列表、详情和手动刷新，每次取首个完整快照即释放连接。不终止任务或读取输出正文 |
| 工作区 | workspace-controller 增加 updateEnvironment、checkResources 和 archiveAllSessions。前两者涉及完整目录集与即时可用性。批量归档遇运行中会话整体拒绝 | 未接入环境编辑和批量归档，现有单会话归档不模拟批量操作 |
| 路径交接 | session-controller 移除 canOpenWorkspacePath、openWorkspacePath、workspacePathApplications | 手机沿用 workspaceFiles 授权预览及系统打开，不请求旧方法 |
| 终端 | terminal-controller 新增 watch、handBack，涉及终端列表订阅、交还控制和确认 | 未接入交互式终端，后台任务查看器只读 |
| 其他入口 | settings-controller、gateway、remote-access、remotes 的入口装饰方法名集合无新增或删除 | 本轮不据此推断所有参数和所有部署方式兼容 |

真机复核补充：`NativeFileSearchPanel` 将 `hidden`、`ignore`、`exclusions` 作为布尔参数传入 `@Builder` 时，结果请求已经使用切换后的值，但 chip 的文本、勾选与背景保持旧值。ArkUI 的值参数 builder 不随参数变化刷新，因此三个 chip 改为在组件 build 中直接读取 `@State`。合成 fixture 的默认排除样例也必须匹配当前查询，故使用 `docs/dist/bundle.js` 而非无法被 `docs` 查询命中的根级 `dist/bundle.js`。

实现和回归范围见 [本轮规格](../specs/2026-12-27-dsh04-features.md)。插件版本为 0.5.1。手机需配套更新本地插件，旧包不包含新增请求。本轮不发布远程制品。
