// Portly ships from this fork's GitHub Releases; the upstream download flow is gone.
export const GITHUB_REPO = 'yishu-ziyu/what-the-port'
export const GITHUB_URL = `https://github.com/${GITHUB_REPO}`
export const DOWNLOAD_URL = `${GITHUB_URL}/releases/latest`
export const UPSTREAM_URL = 'https://github.com/tomjohndesign/what-the-port'

// One entry per scroll step. `scene` is the room the laptop sits in while this
// section is on screen; `menu` is its label in the fake menu bar; `logo` is the
// logo colour that stands out against that room's (deliberately plain) top centre.
export const SECTIONS = [
  {
    id: 'servers',
    menu: 'Servers',
    menuZh: '服务器',
    scene: 'house',
    logo: 'dark',
  },
  {
    id: 'sessions',
    menu: 'Sessions',
    menuZh: '会话',
    scene: 'coffee-shop',
    logo: 'light',
  },
  {
    id: 'leaks',
    menu: 'Leaks',
    menuZh: '泄漏',
    scene: 'home-office',
    logo: 'light',
  },
  {
    id: 'clean-up',
    menu: 'Clean up',
    menuZh: '清理',
    scene: 'coworking',
    logo: 'light',
  },
  {
    id: 'terminal',
    menu: 'Terminal',
    menuZh: '终端',
    scene: 'tech-office',
    logo: 'light',
  },
  {
    id: 'get-it',
    menu: 'Download',
    menuZh: '下载',
    scene: 'corporate-office',
    logo: 'light',
  },
] as const

export const LEAKS = 2
export const TERMINAL = 4
export const GET_IT = SECTIONS.length - 1
