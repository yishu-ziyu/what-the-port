const fs = require('fs')
const path = require('path')

// Portly is downloaded from this fork's GitHub Releases. Old links to the
// upstream file names and /download all land on the latest release.
const RELEASES = 'https://github.com/yishu-ziyu/what-the-port/releases/latest'

// The Mac app's version, for the site's structured data (lib/content.ts). CI builds
// with the whole repo; anywhere the app source is missing, the version is left out.
let appVersion = ''
try {
  const plist = fs.readFileSync(path.join(__dirname, 'WhatThePort/Info.plist'), 'utf8')
  appVersion = plist.match(/<key>CFBundleShortVersionString<\/key>\s*<string>([^<]+)<\/string>/)?.[1] ?? ''
} catch {}

/** @type {import('next').NextConfig} */
const nextConfig = {
  env: { APP_VERSION: appVersion },
  async redirects() {
    return ['/download', '/Portly.dmg', '/WhatThePort.dmg', '/WhatThePort.zip'].map((source) => ({
      source,
      destination: RELEASES,
      permanent: false,
    }))
  },
}

module.exports = nextConfig
