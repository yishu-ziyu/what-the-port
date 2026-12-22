import styles from './landing.module.css'
import {
  AppleIcon,
  ClaudeIcon,
  CodexIcon,
  Colon,
  type ColonState,
  ConductorIcon,
  GitHubIcon,
  VercelIcon,
} from './icons'
import { track } from '@vercel/analytics'
import { portColor } from './servers'
import { DOWNLOAD_URL, GITHUB_URL } from './sections'
import { useT } from './i18n'

// Marketing copy for each section. Shared by the laptop screen and the small-screen layout.

function PortLabel({ port, colon, label }: { port: string; colon: ColonState; label: string }) {
  return (
    <div className={styles.portLabel}>
      <Colon state={colon} color={portColor(port)} />
      <span className={styles.portLabelPort} style={{ color: portColor(port) }}>
        {port}
      </span>
      <span className={styles.portLabelName}>{label}</span>
    </div>
  )
}

export function Cta({ stars, location }: { stars: number | null; location: string }) {
  const t = useT()
  return (
    <div className={styles.cta}>
      <div className={styles.ctaButtons}>
        <a
          className={styles.download}
          href={DOWNLOAD_URL}
          target="_blank"
          rel="noopener noreferrer"
          onClick={() => track('Download', { location })}
        >
          <AppleIcon />
          {t('下载 macOS 版', 'Download for macOS')}
        </a>
        <a className={styles.github} href={GITHUB_URL} target="_blank" rel="noopener noreferrer">
          <GitHubIcon />
          {t('在 GitHub 上标星', 'Star on GitHub')}
          {!!stars && <span className={styles.githubCount}>{stars}</span>}
        </a>
      </div>
      <p className={styles.ctaMeta}>
        {t('免费开源 · macOS 14 及以上 · 无需注册', 'Free and open source · macOS 14 or later · No account')}
      </p>
    </div>
  )
}

type Translate = ReturnType<typeof useT>

const tools = (t: Translate) => [
  {
    name: 'Claude Code',
    detail: 'claude --resume',
    icon: <ClaudeIcon color="#F5F5F7" size={14} width={1.3} />,
  },
  {
    name: 'Codex',
    detail: 'codex resume',
    icon: <CodexIcon color="#F5F5F7" size={14} width={1.1} />,
  },
  {
    name: 'Conductor',
    detail: t('工作区名称', 'workspace name'),
    icon: <ConductorIcon />,
  },
  {
    name: 'Vercel',
    detail: t('每个分支的预览', 'preview per branch'),
    icon: <VercelIcon />,
  },
]

const commands = (t: Translate) => [
  {
    name: 'wtp',
    detail: t('浏览、打开和停止服务器', 'Browse, open and stop servers'),
  },
  { name: 'wtp list', detail: t('打印列表后退出', 'Print them and exit') },
  {
    name: 'wtp list --json',
    detail: t('给脚本和 AI 助手用', 'For scripts and agents'),
  },
]

const facts = (t: Translate) => [
  {
    name: t('原生', 'Native'),
    detail: t('Swift 编写，不用 Electron，不占程序坞。', 'Swift, no Electron, no Dock icon.'),
  },
  {
    name: t('隐私', 'Privacy'),
    detail: t(
      '端口在本机扫描；AI 用量按需查询；云端字幕只在你开启时使用。',
      'Local port scans; provider usage on request; cloud captions only when started.',
    ),
  },
  { name: t('快捷键', 'Shortcut'), detail: '⌥⌘P', mono: true },
  {
    name: t('截图', 'Screenshot'),
    detail: t('⌘X（需手动开启，会替代剪切）', '⌘X (opt-in; replaces Cut)'),
    mono: true,
  },
  {
    name: t('实时字幕', 'Live captions'),
    detail: t(
      '紧凑字幕 · 实色或透明 · 本机识别或阶跃 Step Plan',
      'Compact captions · Solid or transparent · Local ASR or Step Plan',
    ),
  },
  {
    name: t('AI 用量', 'AI usage'),
    detail: t(
      '默认关闭，在“设置 → 通用”开启 · 支持九家服务 · 本站为演示数据',
      'Off by default · Enable in Settings → General · Nine providers · Demo data on this site',
    ),
  },
]

export function SectionCopy({ index, stars }: { index: number; stars: number | null }) {
  const t = useT()
  switch (index) {
    case 0:
      return (
        <div className={styles.copy}>
          <h1 className={styles.headline}>
            {t('Mac 上的每个开发服务，都在菜单栏里。', 'Every dev server on your Mac, in the menu bar.')}
          </h1>
          <p className={styles.body}>
            {t(
              '它是什么、在哪个分支、哪个 AI 助手启动的、占了多少资源，一眼看清。忘了关的，一键停掉。',
              'What it is, what branch it’s on, which agent started it, and what it’s costing you. Stop the ones you forgot about in one click.',
            )}
          </p>
          <Cta stars={stars} location="hero" />
        </div>
      )
    case 1:
      return (
        <div className={styles.copy}>
          <PortLabel port="3000" colon="on" label={t('会话', 'Sessions')} />
          <h2 className={styles.headline}>{t('知道是哪个 AI 助手启动的。', 'Knows which agent started it.')}</h2>
          <p className={styles.body}>
            {t(
              '由 Claude Code、Codex 或 Conductor 启动的服务，会关联回启动它的会话。可以接着聊、查看分支，或打开同一提交的 Vercel 预览。',
              'Servers launched by Claude Code, Codex or Conductor link back to the session that started them. Pick up the conversation, check the branch, or open the Vercel preview for the same commit.',
            )}
          </p>
          <ul className={styles.list}>
            {tools(t).map((tool) => (
              <li key={tool.name} className={styles.listRow}>
                <span className={styles.toolIcon}>{tool.icon}</span>
                <span className={styles.listName}>{tool.name}</span>
                <span className={styles.listDetail}>{tool.detail}</span>
              </li>
            ))}
          </ul>
        </div>
      )
    case 2:
      return (
        <div className={styles.copy}>
          <PortLabel port="6006" colon="amber" label={t('泄漏', 'Leaks')} />
          <h2 className={styles.headline}>{t('比风扇先察觉。', 'Notices before your fans do.')}</h2>
          <p className={styles.body}>
            {t(
              '服务超过 2 GB，或 10 分钟内增长 500 MB 并持续 30 秒（一闪而过的编译峰值不算），菜单栏会变成琥珀色，并发一条安静的通知。崩溃、卡死和预览构建失败也会标出来。',
              'When a server passes 2 GB or grows 500 MB in ten minutes and holds it for 30 seconds, the menu bar turns amber and you get one quiet notification — a build spike that exits doesn’t count. Crashed, hung and failed preview builds get flagged too.',
            )}
          </p>
        </div>
      )
    case 3:
      return (
        <div className={styles.copy}>
          <PortLabel port="8000" colon="idle" label={t('清理', 'Clean up')} />
          <h2 className={styles.headline}>{t('把忘了关的停掉。', 'Stops the ones you forgot.')}</h2>
          <p className={styles.body}>
            {t(
              '列表分成“可清理 / 在用 / 后台工具”三组。清理会预选目录已删除或闲置数小时的服务，勾好后由清快停掉每个服务自己的进程树。数据库、AI 记忆和连接器不会被建议清理。',
              'The list is grouped into Can clean up, In use and Background tools. Clean up preselects servers from deleted worktrees or idle for hours; tick the ones to go and Portly stops each server’s own process tree. Databases, AI memory and connectors are never suggested.',
            )}
          </p>
        </div>
      )
    case 4:
      return (
        <div className={styles.copy}>
          <PortLabel port="5173" colon="on" label={t('终端', 'Terminal')} />
          <h2 className={styles.headline}>WTP TUI</h2>
          <p className={styles.body}>
            {t('在终端输入 ', 'Type ')}
            <span className={styles.inlineMono}>wtp</span>
            {t(
              '，就能看到同样的服务器、详情和清理，用终端自己的配色。点一下窗口试试：方向键移动，空格打开操作，q 退出。',
              ' for the same servers, details and Clean up in your terminal, in its own colours. Click the window and try it: arrow keys to move, space for actions, q to quit.',
            )}
          </p>
          <ul className={styles.list}>
            {commands(t).map((command) => (
              <li key={command.name} className={styles.listRow}>
                <span className={`${styles.listName} ${styles.inlineMono}`}>{command.name}</span>
                <span className={styles.factDetail}>{command.detail}</span>
              </li>
            ))}
          </ul>
        </div>
      )
    default:
      return (
        <div className={styles.copy}>
          <h2 className={styles.headline}>{t('知道什么在跑。', 'Know what’s running.')}</h2>
          <p className={styles.body}>
            {t(
              '一切正常时，菜单栏是两个白点。出问题时，你会知道。',
              'Two white dots when everything’s fine. You’ll know when it isn’t.',
            )}
          </p>
          <Cta stars={stars} location="get-it" />
          <ul className={styles.list}>
            {facts(t).map((fact) => (
              <li key={fact.name} className={styles.listRow} style={{ height: 44 }}>
                <span className={styles.listName} style={{ flexGrow: 0, width: 120 }}>
                  {fact.name}
                </span>
                <span className={fact.mono ? styles.listDetail : styles.factDetail}>{fact.detail}</span>
              </li>
            ))}
          </ul>
        </div>
      )
  }
}
