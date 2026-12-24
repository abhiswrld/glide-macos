import { useState, useEffect, useRef } from 'react'
import { motion, useScroll, useTransform, useSpring, AnimatePresence } from 'framer-motion'
import { ArrowUpRight, Plus } from 'lucide-react'
import InteractivePopover from './components/InteractivePopover'
import ChargeStory from './components/ChargeStory'
import './index.css'

const RELEASE_DMG_URL =
  'https://github.com/abhiswrld/glide-macos/releases/latest/download/Glide.dmg'
const CHECKOUT_BASE_URL =
  'https://glide-macos.lemonsqueezy.com/checkout/buy/9b948b21-96f0-4588-b654-a7ebcc904d9b'

const SHOWCASE_TABS = [
  {
    id: 'limit',
    label: 'Charge Limit',
    line: 'Cap charging anywhere from 60% to 100%. Works on macOS Sequoia, Tahoe, and macOS 27.',
    images: ['/shot1-stats.png', '/shot2-limit.png'],
  },
  {
    id: 'protection',
    label: 'Protection',
    line: 'Pause charging when things get hot, sail between two limits, discharge on AC, or calibrate.',
    images: ['/shot3-features.png'],
  },
  {
    id: 'history',
    label: 'History',
    line: 'Watch charge levels over the last 2–12 hours alongside cycle count, temperature, and health.',
    images: ['/shot5-chart.png', '/shot4-health.png'],
  },
]

const FAQS = [
  {
    q: 'Which Macs and macOS versions work?',
    a: 'macOS 15 Sequoia, macOS 26 Tahoe, and macOS 27 on Apple Silicon (and supported Intel Macs).',
  },
  {
    q: 'Does it work while my Mac sleeps?',
    a: 'Yes. Limits stay active through sleep and automatically reconcile when your Mac wakes up.',
  },
  {
    q: 'Why does it ask for my password once?',
    a: 'Glide installs a tiny background helper so it can safely manage charging hardware while keeping the menu bar app lightweight.',
  },
  {
    q: 'Why isn’t it on the Mac App Store?',
    a: 'Mac App Store sandboxing blocks hardware battery controls. Direct download is the only way it can work.',
  },
]

export default function App() {
  const [remainingFree, setRemainingFree] = useState(250)
  const [activeShowcase, setActiveShowcase] = useState('limit')
  const [openFaq, setOpenFaq] = useState(-1)

  const heroRef = useRef(null)
  const { scrollYProgress: pageProgress } = useScroll()
  const scaleX = useSpring(pageProgress, { stiffness: 130, damping: 28, restDelta: 0.001 })

  const { scrollYProgress: heroScroll } = useScroll({
    target: heroRef,
    offset: ['start start', 'end start'],
  })
  const demoY = useTransform(heroScroll, [0, 1], [0, -56])
  const copyY = useTransform(heroScroll, [0, 1], [0, 36])

  const finaleRef = useRef(null)
  const { scrollYProgress: finaleScroll } = useScroll({
    target: finaleRef,
    offset: ['start end', 'end end'],
  })
  const wordmarkY = useTransform(finaleScroll, [0, 1], [48, 0])

  useEffect(() => {
    fetch('/api/counter')
      .then((r) => r.json())
      .then((d) => {
        if (d && typeof d.remaining === 'number') setRemainingFree(d.remaining)
      })
      .catch(() => {})
  }, [])

  const checkoutUrl = `${CHECKOUT_BASE_URL}${
    remainingFree > 0 ? '?checkout[discount_code]=EARLYBIRD' : ''
  }`

  const showcase = SHOWCASE_TABS.find((t) => t.id === activeShowcase) ?? SHOWCASE_TABS[0]

  return (
    <div className="site">
      <div className="grain" aria-hidden="true" />
      <motion.div className="scroll-rail" style={{ scaleX }} aria-hidden="true" />

      {/* Topbar */}
      <header className="topbar">
        <a href="#" className="topbar-brand">
          <img src="/app-icon.png" alt="Glide" className="topbar-icon" />
          Glide
        </a>
        <nav className="topbar-nav" aria-label="Primary">
          <a href="#features">Features</a>
          <a href="#pricing">Pricing</a>
          <a href="#faq">FAQ</a>
        </nav>
        <a href={RELEASE_DMG_URL} className="topbar-cta">
          Download
          <ArrowUpRight size={14} strokeWidth={1.8} />
        </a>
      </header>

      <main>
        {/* Hero */}
        <section ref={heroRef} className="hero">
          <div className="container hero-layout">
            <motion.div
              className="hero-text"
              style={{ y: copyY }}
              initial={{ opacity: 0, y: 18 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.7, ease: [0.19, 1, 0.22, 1] }}
            >
              <h1 className="hero-headline">
                Battery care
                <br />
                for <em>Mac.</em>
              </h1>

              <p className="hero-lead">
                Limit charging, pause when it gets hot, and track real battery health from your
                menu bar.
              </p>

              <div className="hero-actions">
                <a href={RELEASE_DMG_URL} className="cta-pill light">
                  Download Free
                  <ArrowUpRight size={15} strokeWidth={2} />
                </a>
                <a href="#pricing" className="cta-pill outline">
                  Pro — $5 once
                </a>
              </div>

              <div className="hero-meta">macOS 15, 26 &amp; 27 · Apple Silicon &amp; Intel</div>
            </motion.div>

            <motion.div
              className="hero-object"
              style={{ y: demoY }}
              initial={{ opacity: 0, y: 28 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.85, delay: 0.08, ease: [0.19, 1, 0.22, 1] }}
            >
              <InteractivePopover />
            </motion.div>
          </div>
        </section>

        {/* Interactive Charge Curve */}
        <ChargeStory />

        {/* Interactive Screenshot Switcher */}
        <section id="features" className="showcase-section">
          <div className="container">
            <div className="showcase-head">
              <h2>Inside the app.</h2>
              <div className="showcase-tabs" role="tablist" aria-label="App views">
                {SHOWCASE_TABS.map((t) => (
                  <button
                    key={t.id}
                    type="button"
                    role="tab"
                    aria-selected={activeShowcase === t.id}
                    className={activeShowcase === t.id ? 'active' : ''}
                    onClick={() => setActiveShowcase(t.id)}
                  >
                    {activeShowcase === t.id && (
                      <motion.span
                        layoutId="showcasePill"
                        className="showcase-pill-bg"
                        transition={{ type: 'spring', stiffness: 360, damping: 32 }}
                      />
                    )}
                    <span className="showcase-tab-text">{t.label}</span>
                  </button>
                ))}
              </div>
            </div>

            <div className="showcase-stage">
              <AnimatePresence mode="wait">
                <motion.div
                  key={showcase.id}
                  initial={{ opacity: 0, y: 14, scale: 0.985 }}
                  animate={{ opacity: 1, y: 0, scale: 1 }}
                  exit={{ opacity: 0, y: -10, scale: 0.985 }}
                  transition={{ duration: 0.28, ease: [0.19, 1, 0.22, 1] }}
                  className={`showcase-shots ${showcase.images.length === 1 ? 'single' : 'pair'}`}
                >
                  {showcase.images.map((src) => (
                    <div key={src} className="shot-pedestal">
                      <img src={src} alt={`Glide ${showcase.label}`} loading="lazy" />
                    </div>
                  ))}
                </motion.div>
              </AnimatePresence>

              <AnimatePresence mode="wait">
                <motion.p
                  key={showcase.id}
                  initial={{ opacity: 0, y: 6 }}
                  animate={{ opacity: 1, y: 0 }}
                  exit={{ opacity: 0, y: -6 }}
                  transition={{ duration: 0.2 }}
                  className="showcase-line"
                >
                  {showcase.line}
                </motion.p>
              </AnimatePresence>
            </div>
          </div>
        </section>

        {/* Pricing */}
        <section id="pricing" className="pricing-section">
          <div className="container">
            <h2 className="section-heading">Pricing.</h2>

            <div className="price-split">
              <div className="price-col">
                <div className="price-head">
                  <span className="tier-name">Free</span>
                  <span className="price-num tabular">$0</span>
                </div>
                <ul className="price-items">
                  <li>Charge limits (60%–100%)</li>
                  <li>Live battery stats &amp; wattage</li>
                  <li>History charts</li>
                  <li>Open source on GitHub</li>
                </ul>
                <div className="price-action">
                  <a href={RELEASE_DMG_URL} className="cta-pill outline">
                    Download Free
                    <ArrowUpRight size={15} />
                  </a>
                </div>
              </div>

              <div className="price-col pro">
                <div className="price-head">
                  <span className="tier-name green">Pro · One-time</span>
                  <span className="price-num tabular">$5</span>
                </div>
                <ul className="price-items">
                  <li>Everything in Free</li>
                  <li>Sailing Mode &amp; Heat Protection</li>
                  <li>Smart Charging Schedule</li>
                  <li>Force Discharge &amp; Calibration</li>
                  <li>Custom menu bar icons &amp; MagSafe LED</li>
                </ul>
                <div className="price-action">
                  <a
                    href={checkoutUrl}
                    target="_blank"
                    rel="noreferrer"
                    className="cta-pill light"
                  >
                    Get Glide Pro
                    <ArrowUpRight size={15} />
                  </a>
                  {remainingFree > 0 && (
                    <p className="promo-line tabular">
                      {remainingFree} free early copies left · code <strong>EARLYBIRD</strong>
                    </p>
                  )}
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* FAQ */}
        <section id="faq" className="faq-section">
          <div className="container">
            <h2 className="section-heading">FAQ.</h2>

            <div className="faq-rows">
              {FAQS.map((item, i) => {
                const open = openFaq === i
                return (
                  <div key={item.q} className="faq-row">
                    <button
                      type="button"
                      className="faq-btn"
                      onClick={() => setOpenFaq(open ? -1 : i)}
                      aria-expanded={open}
                    >
                      <span className="faq-q">{item.q}</span>
                      <Plus
                        size={18}
                        strokeWidth={1.6}
                        className={`faq-plus ${open ? 'open' : ''}`}
                      />
                    </button>
                    <AnimatePresence initial={false}>
                      {open && (
                        <motion.div
                          initial={{ height: 0, opacity: 0 }}
                          animate={{ height: 'auto', opacity: 1 }}
                          exit={{ height: 0, opacity: 0 }}
                          transition={{ duration: 0.24, ease: [0.19, 1, 0.22, 1] }}
                          style={{ overflow: 'hidden' }}
                        >
                          <p className="faq-a">{item.a}</p>
                        </motion.div>
                      )}
                    </AnimatePresence>
                  </div>
                )
              })}
            </div>
          </div>
        </section>
      </main>

      {/* Footer */}
      <footer ref={finaleRef} className="finale">
        <div className="container">
          <div className="finale-links">
            <a href={RELEASE_DMG_URL}>Download</a>
            <a href="https://github.com/abhiswrld/glide-macos" target="_blank" rel="noreferrer">
              GitHub
            </a>
            <a
              href="https://github.com/abhiswrld/glide-macos/releases"
              target="_blank"
              rel="noreferrer"
            >
              Releases
            </a>
            <a href="mailto:khanna.abhinav06@gmail.com">khanna.abhinav06@gmail.com</a>
          </div>

          <motion.div className="finale-wordmark" style={{ y: wordmarkY }} aria-hidden="true">
            Glide
          </motion.div>
        </div>
      </footer>
    </div>
  )
}
