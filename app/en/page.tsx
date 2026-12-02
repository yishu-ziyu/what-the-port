import type { Metadata } from 'next'
import Landing from '../components/Landing'
import { JsonLd } from '../components/JsonLd'
import { softwareApplication, website } from '@/lib/structured-data'
import { SITE_DESCRIPTION_EN, SITE_TITLE_EN } from '@/lib/content'

export const metadata: Metadata = {
  title: { absolute: SITE_TITLE_EN },
  description: SITE_DESCRIPTION_EN,
  alternates: { canonical: '/en', languages: { 'zh-CN': '/', en: '/en' } },
  openGraph: { url: '/en', title: SITE_TITLE_EN, description: SITE_DESCRIPTION_EN, locale: 'en_US' },
}

export default function HomeEn() {
  return (
    <>
      <JsonLd data={[softwareApplication(), website()]} />
      <Landing lang="en" />
    </>
  )
}
