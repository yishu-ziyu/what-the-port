import styles from './guides.module.css'
import { Footer, Header } from './Chrome'
import { LangProvider } from '../components/i18n'

export default function GuidesLayout({ children }: { children: React.ReactNode }) {
  // Guides are English only for now, so mark the page as English.
  return (
    <LangProvider lang="en">
      <div className={styles.page}>
        <Header />
        <main className={styles.main}>{children}</main>
        <Footer />
      </div>
    </LangProvider>
  )
}
