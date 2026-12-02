'use client'

import { createContext, type ReactNode, useContext, useEffect } from 'react'

// The site is bilingual: Chinese at /, English at /en. Copy lives next to the
// component that shows it, as a zh/en pair picked by the page's language.
export type Lang = 'zh' | 'en'

const LangContext = createContext<Lang>('zh')

export function LangProvider({ lang, children }: { lang: Lang; children: ReactNode }) {
  // The root layout renders <html lang="zh-CN">; the English page corrects it.
  useEffect(() => {
    document.documentElement.lang = lang === 'zh' ? 'zh-CN' : 'en'
  }, [lang])
  return <LangContext.Provider value={lang}>{children}</LangContext.Provider>
}

export const useLang = () => useContext(LangContext)

/** `t('中文', 'English')` returns the string for the current page. */
export function useT() {
  const lang = useLang()
  return <T,>(zh: T, en: T): T => (lang === 'zh' ? zh : en)
}

/** Home page of the other language, for the switcher. */
export const otherHome = (lang: Lang) => (lang === 'zh' ? '/en' : '/')
