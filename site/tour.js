// Each target uses the original Mock layout bounds [left, top, right, bottom] in pixels.
// The images omit 126 px above and 60 px below the app, then scale by 2/3.
export const groups = [
  ['会话', 'Sessions'],
  ['工作区', 'Workspace'],
  ['扩展', 'Extensions']
];

function target(bounds, zh, en, noteZh, noteEn) {
  return { bounds, name: [zh, en], note: [noteZh, noteEn] };
}

export const scenes = [
  {
    id: 'conversation', group: 0,
    title: ['会话与任务计划', 'Chat and plans'],
    description: [
      '在手机上跟进 DeepSeek Harness 的工作。展开任务计划查看进度，核对改动的文件，再发一条消息继续。',
      'Follow DeepSeek Harness on your phone. Check the plan, review file changes and send a follow-up in the same chat.'
    ],
    targets: [
      target([54,317,1206,468], '任务计划', 'Task plan', '展开计划，查看哪些步骤已完成、正在执行或仍在等待。', 'Expand the plan to see completed, active and pending steps.'),
      target([54,1602,1206,2362], '文件改动', 'File changes', '按文件核对增删行数，点文件名查看内容。', 'Check the lines added and removed, then open a file to review it.'),
      target([54,2455,1206,2777], '消息输入栏', 'Composer', '选择模型和权限，附上图片或文件，继续当前会话。', 'Choose a model and permissions, attach files or images and send your message.')
    ]
  },
  {
    id: 'process', group: 0,
    title: ['工作过程', 'Activity log'],
    description: [
      '展开一条回复的工作过程，按执行顺序查看读过的文件、运行的命令和写入的改动。',
      'Expand a reply to trace the files read, commands run and edits made in order.'
    ],
    targets: [
      target([54,971,1173,1120], '读取文件', 'File read', '这个步骤读取了鸿蒙项目的构建配置。', 'This step reads the HarmonyOS build configuration.'),
      target([54,1127,1173,1276], '执行命令', 'Command', '展开命令行，检查构建参数和执行结果。', 'Expand the command to inspect build arguments and output.'),
      target([54,1282,1173,1431], '修改文件', 'File edit', '查看这一步具体新增和删除的内容。', 'View the additions and deletions from this step.')
    ]
  },
  {
    id: 'agents', group: 0,
    title: ['子智能体', 'Subagents'],
    description: [
      '主会话分派出去的工作都列在这里。打开子会话查看结果，或给仍可继续的智能体补充要求。',
      'See delegated work in one place. Open a child session to review its result or add instructions when follow-ups are available.'
    ],
    targets: [
      target([1,1771,1259,1947], '可继续', 'Follow-up', '进入子会话后，可以继续发送消息。', 'Open this child session to send another message.'),
      target([1,1950,1259,2126], '一次性', 'One-shot', '一次性任务保留执行记录，供返回查看。', 'The activity of a one-shot task remains available for review.'),
      target([1,2308,1259,2484], '外部任务', 'External task', '外部任务会标明来源和当前能否打开。', 'External tasks show whether their sessions can be opened.')
    ]
  },
  {
    id: 'approval', group: 0,
    title: ['操作审批', 'Approvals'],
    description: [
      '当智能体申请写入工作区时，先看清操作的范围和理由，再决定拒绝或只允许这一次。',
      'When an agent requests a workspace edit, check its scope and reason before denying it or granting access once.'
    ],
    targets: [
      target([77,2036,1183,2216], '范围与理由', 'Request details', '本例申请写入一次界面修复，修改范围限于工作区。', 'This example requests a single UI fix inside the workspace.'),
      target([714,2232,882,2381], '拒绝', 'Deny', '拒绝当前操作，保留会话上下文。', 'Decline the requested action and keep the conversation.'),
      target([909,2232,1165,2381], '允许一次', 'Allow once', '只批准当前请求，不改变会话的默认权限。', 'Approve only this request and keep the session permission preset.')
    ]
  },
  {
    id: 'question', group: 0,
    title: ['交互提问', 'Questions'],
    description: [
      '遇到需要你决定的细节，智能体可以在会话中提问。选一个方案，或直接写下自己的要求。',
      'When an agent needs a decision, choose a suggested option or type your own answer in the conversation.'
    ],
    targets: [
      target([80,1700,1180,2024], '候选方案', 'Options', '对照选项下面的说明，选择适合的方案。', 'Read the descriptions to compare the options.'),
      target([169,2063,1165,2186], '自定义回答', 'Custom answer', '建议的方案不合适时，可以用自己的话回答。', 'Write your own response if the suggestions do not fit.'),
      target([1010,2239,1178,2388], '提交回答', 'Submit', '作答后提交，让智能体按你的选择继续。', 'Submit your answer so the agent can continue.')
    ]
  },
  {
    id: 'workspace', group: 1,
    title: ['工作区与会话', 'Workspaces'],
    description: [
      '从侧栏回到置顶会话，搜索过去的对话，或在另一个项目里开始新任务。',
      'Return to a pinned chat, search past conversations or start a task in another project from the sidebar.'
    ],
    targets: [
      target([733,162,882,311], '搜索会话', 'Search', '输入关键词，查找相关会话和消息。', 'Use keywords to find sessions and messages.'),
      target([40,344,1044,493], '新会话', 'New chat', '先选择工作区，再在对应的项目中开始。', 'Select a workspace to start in the right project.'),
      target([54,1167,1031,1316], '置顶会话', 'Pinned chats', '把常用会话固定在工作区列表上方。', 'Keep frequent conversations above the workspace list.')
    ]
  },
  {
    id: 'files', group: 1,
    title: ['文件浏览', 'Files'],
    description: [
      '从会话打开工作区，沿目录查找项目文件。点文件名预览，或下载到手机。',
      'Open the workspace from your chat. Browse folders, preview a file or download a copy to your phone.'
    ],
    targets: [
      target([734,169,883,318], '文件搜索', 'Search files', '按名称在当前工作区查找文件。', 'Find files by name in the current workspace.'),
      target([81,959,1014,1121], '进入文件夹', 'Folder', '打开 docs 文件夹，继续浏览项目文档。', 'Open the docs folder to browse project documentation.'),
      target([81,2410,1014,2572], '打开文件', 'Open file', '点 BUILDING.md 查看构建说明。', 'Open BUILDING.md to read the build instructions.')
    ]
  },
  {
    id: 'preview', group: 1,
    title: ['文件预览', 'File preview'],
    description: [
      '在工作区直接查看图片、Markdown、PDF 和 HTML。这里打开的是一张 SVG 图，可以切换到源码检查细节。',
      'Preview images, Markdown, PDFs and HTML in place. This SVG can also be inspected as source code.'
    ],
    targets: [
      target([54,169,720,318], '文件信息', 'File details', '顶部显示文件名和大小，方便核对当前文件。', 'The header shows the filename and size.'),
      target([734,169,883,318], '切换源码', 'View source', '在渲染结果与 SVG 源码之间切换。', 'Switch between the rendered image and its SVG source.'),
      target([896,169,1045,318], '下载原件', 'Download', '保存原文件，保留工作区中的版本。', 'Save a local copy without changing the workspace file.')
    ]
  },
  {
    id: 'plugins', group: 2,
    title: ['插件管理', 'Plugins'],
    description: [
      '查看 Harness 已安装的插件和运行状态。按需启用工具，或检查可以添加的新插件。',
      'Review installed plugins and their status in Harness. Enable the tools you need or explore available plugins.'
    ],
    targets: [
      target([54,351,1200,500], '查找插件', 'Search', '在插件列表中快速筛选名称。', 'Filter the list by plugin name.'),
      target([1012,1006,1134,1074], '启用开关', 'Enable switch', '切换插件状态后，列表会刷新显示实际结果。', 'The list refreshes to show the confirmed plugin state.'),
      target([991,1870,1139,2019], '添加插件', 'Add plugin', '安装前检查插件来源与构建请求。', 'Check the plugin source and any build requests before installing.')
    ]
  },
  {
    id: 'automation', group: 2,
    title: ['自动化任务', 'Automation'],
    description: [
      '把每天的构建检查、每周的文档整理交给 Harness 定时运行。在手机上核对下次执行时间，按需调整计划。',
      'Schedule daily build checks or weekly documentation reviews in Harness. Check the next run and adjust the schedule on your phone.'
    ],
    targets: [
      target([1058,155,1207,304], '新建任务', 'New task', '设置任务说明、工作区与执行周期。', 'Set the instructions, workspace and schedule.'),
      target([54,533,1206,682], '状态筛选', 'Status filter', '按运行中、已暂停或已结束筛选任务。', 'Filter active, paused or completed tasks.'),
      target([54,708,1206,965], '定时计划', 'Schedule', '查看下一次运行时间，进入详情调整任务。', 'Check the next run and open the details to edit the task.')
    ]
  }
];

export function imagePath(scene, theme) {
  return `assets/tour/${scene.id}-${theme}.webp`;
}

export function highlight(scene, index, theme) {
  const [x, y, right, bottom] = scene.targets[index].bounds;
  // The dark process fixture was scrolled 13 px further up.
  const offset = scene.id === 'process' && theme === 'dark' ? 13 : 0;
  return {
    left: x / 1260, top: (y - 126 - offset) / 2658,
    width: (right - x) / 1260, height: (bottom - y) / 2658
  };
}
