import { useState, useRef } from 'react'
import { motion, AnimatePresence } from 'framer-motion'
import {
  Wind,
  ThermometerSun,
  Monitor,
  Plane,
  Leaf,
  Moon,
  Flame,
  Bell,
  Clock,
  Keyboard,
  ArrowUpCircle,
  Heart,
  RefreshCw,
} from 'lucide-react'

const INITIAL_PROFILES = [
  { id: 'desk', name: 'Desk', limit: 80, topUp: false, icon: Monitor },
  { id: 'travel', name: 'Travel', limit: 100, topUp: true, icon: Plane },
  { id: 'preserve', name: 'Preserve', limit: 60, topUp: false, icon: Leaf },
  { id: 'focus', name: 'Focus', limit: 70, topUp: false, icon: Moon },
  { id: 'gaming', name: 'Gaming', limit: 85, topUp: false, icon: Flame },
]

const SESSIONS = [
  {
    id: 's1',
    label: 'Today · 1:12 PM',
    range: '24% → 80%',
    duration: '38m',
    peakWatts: 62,
    peakTemp: 32.1,
    watts: [56, 61, 62, 60, 58, 51, 41, 29, 17, 7],
    temp: [28.2, 29.0, 30.1, 31.3, 32.1, 31.9, 31.0, 30.2, 29.5, 28.9],
    level: [24, 30, 37, 45, 53, 60, 66, 72, 77, 80],
  },
  {
    id: 's2',
    label: 'Yesterday · 9:40 AM',
    range: '31% → 80%',
    duration: '31m',
    peakWatts: 58,
    peakTemp: 30.8,
    watts: [54, 58, 57, 55, 49, 41, 33, 22, 13, 5],
    temp: [27.4, 28.3, 29.2, 30.1, 30.8, 30.5, 29.8, 29.2, 28.7, 28.2],
    level: [31, 37, 43, 50, 56, 62, 68, 73, 77, 80],
  },
  {
    id: 's3',
    label: 'Mon · 7:15 AM',
    range: '48% → 100%',
    duration: '49m',
    peakWatts: 52,
    peakTemp: 33.4,
    watts: [52, 50, 47, 41, 34, 26, 19, 12, 8, 3],
    temp: [29.1, 30.0, 31.2, 32.4, 33.4, 33.0, 32.1, 31.0, 30.1, 29.4],
    level: [48, 55, 62, 69, 76, 82, 88, 93, 97, 100],
  },
]

const INSIGHTS_BY_RANGE = {
  '1M': { health: '89%', cycles: 479, trend: 'Steady', pace: '~138 / yr', est: 'Holding steady' },
  '6M': { health: '89%', cycles: 479, trend: '−62 mAh', pace: '~146 / yr', est: '~2y 4m' },
  '1Y': { health: '89%', cycles: 479, trend: '−148 mAh', pace: '~154 / yr', est: '~2y 1m' },
  All: { health: '89%', cycles: 479, trend: '−412 mAh', pace: '~161 / yr', est: '~1y 10m' },
}

export function ChargeLimitShowcase() {
  const [showPct, setShowPct] = useState(true)
  const [showWatts, setShowWatts] = useState(true)
  const [showTemp, setShowTemp] = useState(false)
  const [showETA, setShowETA] = useState(true)
  const [mbLimit, setMbLimit] = useState(80)
  const [flash, setFlash] = useState(null)
  const flashTimer = useRef(null)

  const [profiles, setProfiles] = useState(INITIAL_PROFILES)
  const [activeId, setActiveId] = useState('desk')
  const [shortcutFlash, setShortcutFlash] = useState(null)

  const activeProfile = profiles.find((p) => p.id === activeId) ?? profiles[0]

  const triggerFlash = (msg) => {
    setFlash(msg)
    clearTimeout(flashTimer.current)
    flashTimer.current = setTimeout(() => setFlash(null), 1200)
  }

  const nudgeLimit = (delta) => {
    setMbLimit((prev) => {
      const next = Math.max(60, Math.min(100, prev + delta))
      if (next !== prev) triggerFlash(`Limit ${next}%`)
      return next
    })
  }

  const handleWheel = (e) => {
    e.preventDefault()
    nudgeLimit(e.deltaY < 0 ? 5 : -5)
  }

  const mbParts = []
  if (showPct) mbParts.push('64%')
  if (showWatts) mbParts.push('52W')
  if (showTemp) mbParts.push('31.2°C')
  if (showETA) mbParts.push('22m')

  const fireShortcut = (id) => {
    if (id === 'topup') {
      setMbLimit(100)
      triggerFlash('Top-Up 100%')
      setShortcutFlash('Top-Up 100% enabled')
    } else if (id === 'cycle') {
      const idx = profiles.findIndex((p) => p.id === activeId)
      const next = profiles[(idx + 1) % profiles.length]
      setActiveId(next.id)
      setMbLimit(next.topUp ? 100 : next.limit)
      triggerFlash(next.name)
      setShortcutFlash(`Switched to ${next.name}`)
    } else {
      triggerFlash('Discharging')
      setShortcutFlash('Force Discharge toggled')
    }
    setTimeout(() => setShortcutFlash(null), 1800)
  }

  const renameActive = (value) => {
    const clean = value.slice(0, 14)
    setProfiles((prev) => prev.map((p) => (p.id === activeId ? { ...p, name: clean } : p)))
  }

  return (
    <div className="is-pair">
      {/* Left: Menu bar customizer + live scroll wheel */}
      <div className="is-card">
        <div className="is-card-head">
          <span>Menu bar display</span>
          <small>Scroll the pill</small>
        </div>

        <div
          className="is-menubar-mock"
          onWheel={handleWheel}
          title="Scroll up or down to change charge limit ±5%"
        >
          <span className="mb-left">
            <span></span>
            <span>Glide</span>
          </span>
          <div className="is-mb-right">
            <button type="button" className="is-nudge" onClick={() => nudgeLimit(-5)} aria-label="Lower limit">
              −
            </button>
            <span className="mb-pill tabular">
              <span className="mb-dot" style={{ background: flash ? '#64d2ff' : '#5fd38d' }} />
              {flash ? flash : mbParts.length ? mbParts.join('  ') : 'Icon only'}
            </span>
            <button type="button" className="is-nudge" onClick={() => nudgeLimit(5)} aria-label="Raise limit">
              +
            </button>
          </div>
        </div>

        <div className="is-chip-row">
          <button type="button" className={showPct ? 'active' : ''} onClick={() => setShowPct((v) => !v)}>
            %
          </button>
          <button type="button" className={showWatts ? 'active' : ''} onClick={() => setShowWatts((v) => !v)}>
            W
          </button>
          <button type="button" className={showTemp ? 'active' : ''} onClick={() => setShowTemp((v) => !v)}>
            °C
          </button>
          <button type="button" className={showETA ? 'active' : ''} onClick={() => setShowETA((v) => !v)}>
            ETA
          </button>
        </div>

        <div className="is-kv">
          <span>Current charge limit</span>
          <strong className="tabular" style={{ color: '#5fd38d' }}>
            {mbLimit}%
          </strong>
        </div>
        <div className="is-hint">
          Toggle any readout off for icon-only mode, or scroll directly on the menu bar icon to nudge your limit in 5% steps.
        </div>
      </div>

      {/* Right: 5 editable profiles + global shortcuts */}
      <div className="is-card">
        <div className="is-card-head">
          <span>5 custom profiles</span>
          <small>Click to rename</small>
        </div>

        <div className="pop-profiles">
          <div className="pop-profile-row top">
            {profiles.slice(0, 3).map((p) => {
              const Icon = p.icon
              return (
                <button
                  key={p.id}
                  type="button"
                  className={activeId === p.id ? 'active' : ''}
                  onClick={() => {
                    setActiveId(p.id)
                    setMbLimit(p.topUp ? 100 : p.limit)
                  }}
                >
                  <Icon size={11} />
                  {p.name || 'Profile'}
                </button>
              )
            })}
          </div>
          <div className="pop-profile-row bottom">
            {profiles.slice(3).map((p) => {
              const Icon = p.icon
              return (
                <button
                  key={p.id}
                  type="button"
                  className={activeId === p.id ? 'active' : ''}
                  onClick={() => {
                    setActiveId(p.id)
                    setMbLimit(p.topUp ? 100 : p.limit)
                  }}
                >
                  <Icon size={11} />
                  {p.name || 'Profile'}
                </button>
              )
            })}
          </div>
        </div>

        <div className="is-edit-row">
          <label htmlFor="profile-rename">Name</label>
          <input
            id="profile-rename"
            type="text"
            value={activeProfile.name}
            onChange={(e) => renameActive(e.target.value)}
            placeholder="Profile name"
          />
          <span className="is-limit-tag tabular">
            {activeProfile.topUp ? 'Top-Up 100%' : `${activeProfile.limit}%`}
          </span>
        </div>

        <div className="is-divider" />

        <div className="is-shortcut-head">
          <Keyboard size={13} />
          <span>Try global shortcuts</span>
          {shortcutFlash && <em className="is-toast">{shortcutFlash}</em>}
        </div>
        <div className="is-shortcut-list">
          <button type="button" onClick={() => fireShortcut('topup')}>
            <span className="is-sc-label">
              <ArrowUpCircle size={12} />
              Top-Up 100%
            </span>
            <kbd>⌃⌥T</kbd>
          </button>
          <button type="button" onClick={() => fireShortcut('cycle')}>
            <span className="is-sc-label">
              <RefreshCw size={12} />
              Next Profile
            </span>
            <kbd>⌃⌥P</kbd>
          </button>
          <button type="button" onClick={() => fireShortcut('fd')}>
            <span className="is-sc-label">
              <Flame size={12} />
              Force Discharge
            </span>
            <kbd>⌃⌥D</kbd>
          </button>
        </div>
      </div>
    </div>
  )
}

export function ProtectionShowcase() {
  const [sailingDelta, setSailingDelta] = useState(10)
  const [temp, setTemp] = useState(32)
  const [threshold, setThreshold] = useState(35)
  const [day, setDay] = useState('Mon')
  const [leadMinutes, setLeadMinutes] = useState(90)
  const [departHour, setDepartHour] = useState(9)

  const upperLimit = 80
  const lowerLimit = Math.max(20, upperLimit - sailingDelta)
  const isHot = temp > threshold

  const startHourFloat = departHour - leadMinutes / 60
  const startPct = Math.max(0, Math.min(100, (startHourFloat / 24) * 100))
  const endPct = Math.max(0, Math.min(100, (departHour / 24) * 100))

  const fmtHour = (hFloat) => {
    const wrapped = ((hFloat % 24) + 24) % 24
    const h = Math.floor(wrapped)
    const m = Math.round((wrapped - h) * 60)
    const suffix = h >= 12 ? 'PM' : 'AM'
    const h12 = h % 12 === 0 ? 12 : h % 12
    return `${h12}:${String(m).padStart(2, '0')} ${suffix}`
  }

  return (
    <div className="is-pair">
      {/* Left: Sailing hysteresis + Heat Guard simulator */}
      <div className="is-card">
        <div className="is-card-head">
          <span className="is-title-icon">
            <Wind size={13} color="#6cb4ff" />
            Sailing &amp; Heat Guard
          </span>
          <span
            className="is-badge"
            style={{
              color: isHot ? '#ff6961' : '#5fd38d',
              background: isHot ? 'rgba(255,105,97,0.16)' : 'rgba(95,211,141,0.14)',
            }}
          >
            {isHot ? 'Paused · Cooling' : 'Normal'}
          </span>
        </div>

        <div className="is-block">
          <div className="is-kv">
            <span>Sailing band</span>
            <strong className="tabular" style={{ color: '#6cb4ff' }}>
              {lowerLimit}% – {upperLimit}%
            </strong>
          </div>
          <div className="is-band-track">
            <div
              className="is-band-fill"
              style={{ left: `${lowerLimit}%`, width: `${upperLimit - lowerLimit}%` }}
            />
            <div className="is-band-pin" style={{ left: `${upperLimit}%` }} />
          </div>
          <div className="is-chip-row tight">
            {[5, 10, 15, 20].map((d) => (
              <button
                key={d}
                type="button"
                className={sailingDelta === d ? 'active blue tabular' : 'tabular'}
                onClick={() => setSailingDelta(d)}
              >
                −{d}%
              </button>
            ))}
          </div>
        </div>

        <div className="is-divider" />

        <div className="is-block">
          <div className="is-kv">
            <span className="is-title-icon">
              <ThermometerSun size={13} color="#f0b85c" />
              Battery temperature
            </span>
            <strong className="tabular" style={{ color: isHot ? '#ff6961' : '#f0b85c' }}>
              {temp}°C
            </strong>
          </div>
          <input
            type="range"
            min={26}
            max={44}
            step={1}
            value={temp}
            onChange={(e) => setTemp(Number(e.target.value))}
            className="is-range orange"
            aria-label="Simulated battery temperature"
          />
          <div className="is-kv muted">
            <span>Pause threshold</span>
            <div className="is-mini-stepper">
              <button type="button" onClick={() => setThreshold((t) => Math.max(30, t - 1))}>
                −
              </button>
              <span className="tabular">{threshold}°C</span>
              <button type="button" onClick={() => setThreshold((t) => Math.min(42, t + 1))}>
                +
              </button>
            </div>
          </div>
        </div>
      </div>

      {/* Right: Smart Charging Lead Time & 24h timeline */}
      <div className="is-card">
        <div className="is-card-head">
          <span className="is-title-icon">
            <Clock size={13} color="#bf8cff" />
            Smart Charging
          </span>
          <small>24h schedule</small>
        </div>

        <div className="is-day-row">
          {['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].map((d) => (
            <button
              key={d}
              type="button"
              className={day === d ? 'active' : ''}
              onClick={() => setDay(d)}
            >
              {d.slice(0, 1)}
            </button>
          ))}
        </div>

        <div className="is-timeline">
          <div className="is-tl-bar">
            <motion.div
              className="is-tl-window"
              animate={{ left: `${startPct}%`, width: `${Math.max(2, endPct - startPct)}%` }}
              transition={{ type: 'spring', stiffness: 280, damping: 28 }}
            />
            <motion.div
              className="is-tl-dot"
              animate={{ left: `${endPct}%` }}
              transition={{ type: 'spring', stiffness: 280, damping: 28 }}
            />
          </div>
          <div className="is-tl-labels tabular">
            <span>12A</span>
            <span>6A</span>
            <span>12P</span>
            <span>6P</span>
            <span>12A</span>
          </div>
        </div>

        <div className="is-schedule-summary">
          <strong>
            {day}: 100% by {fmtHour(departHour)}
          </strong>
          <small>
            Holds at 80% until {fmtHour(startHourFloat)}, then pre-charges.
          </small>
        </div>

        <div className="is-kv">
          <span>Leave time</span>
          <strong className="tabular">{fmtHour(departHour)}</strong>
        </div>
        <input
          type="range"
          min={5}
          max={22}
          step={1}
          value={departHour}
          onChange={(e) => setDepartHour(Number(e.target.value))}
          className="is-range purple"
          aria-label="Departure hour"
        />

        <div className="is-chip-row tight">
          {[30, 60, 90, 120, 180].map((m) => (
            <button
              key={m}
              type="button"
              className={leadMinutes === m ? 'active purple tabular' : 'tabular'}
              onClick={() => setLeadMinutes(m)}
            >
              {m >= 60 && m % 60 === 0 ? `${m / 60}h` : `${m}m`}
            </button>
          ))}
        </div>
      </div>
    </div>
  )
}

export function HistoryShowcase() {
  const [sessionId, setSessionId] = useState('s1')
  const [metric, setMetric] = useState('watts')
  const [range, setRange] = useState('6M')
  const [alerts, setAlerts] = useState({ low: true, thermal: true, health: true })

  const session = SESSIONS.find((s) => s.id === sessionId) ?? SESSIONS[0]
  const insight = INSIGHTS_BY_RANGE[range]

  const values = session[metric]
  const minVal = metric === 'watts' ? 0 : metric === 'temp' ? 26 : 0
  const maxVal = metric === 'watts' ? 70 : metric === 'temp' ? 35 : 100
  const stroke = metric === 'watts' ? '#5fd38d' : metric === 'temp' ? '#f0b85c' : '#64d2ff'

  const pts = values
    .map((v, i) => {
      const x = (i / (values.length - 1)) * 280
      const y = 84 - ((v - minVal) / (maxVal - minVal)) * 72
      return `${x.toFixed(1)},${y.toFixed(1)}`
    })
    .join(' ')
  const area = `0,88 ${pts} 280,88`

  return (
    <div className="is-pair">
      {/* Left: Interactive charging session chart & log */}
      <div className="is-card">
        <div className="is-card-head">
          <span className="pop-live-label">
            Charging Session {session.id === 's1' && <em>LIVE</em>}
          </span>
          <div className="pop-mini-switch">
            {[
              ['watts', 'W'],
              ['temp', '°C'],
              ['level', '%'],
            ].map(([id, label]) => (
              <button
                key={id}
                type="button"
                className={metric === id ? 'active' : ''}
                onClick={() => setMetric(id)}
              >
                {label}
              </button>
            ))}
          </div>
        </div>

        <div className="pop-session-meta tabular">
          {session.range} · {session.duration} · peak {session.peakWatts}W · {session.peakTemp}°C
        </div>

        <AnimatePresence mode="wait">
          <motion.svg
            key={`${session.id}-${metric}`}
            initial={{ opacity: 0.25 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0.25 }}
            transition={{ duration: 0.18 }}
            viewBox="0 0 280 90"
            className="pop-chart-svg"
          >
            <defs>
              <linearGradient id="scHistGrad" x1="0" y1="0" x2="0" y2="1">
                <stop offset="0%" stopColor={stroke} stopOpacity="0.28" />
                <stop offset="100%" stopColor={stroke} stopOpacity="0" />
              </linearGradient>
            </defs>
            <polygon points={area} fill="url(#scHistGrad)" />
            <polyline
              points={pts}
              fill="none"
              stroke={stroke}
              strokeWidth="2.4"
              strokeLinejoin="round"
              strokeLinecap="round"
            />
          </motion.svg>
        </AnimatePresence>

        <div className="is-session-list">
          {SESSIONS.map((s) => (
            <button
              key={s.id}
              type="button"
              className={s.id === sessionId ? 'active' : ''}
              onClick={() => setSessionId(s.id)}
            >
              <span>{s.label}</span>
              <span className="tabular is-session-vals">
                <strong>{s.range}</strong> · {s.duration} · {s.peakWatts}W
              </span>
            </button>
          ))}
        </div>
      </div>

      {/* Right: Health Insights + Smart Alerts */}
      <div className="is-card">
        <div className="is-card-head">
          <span className="is-title-icon">
            <Heart size={13} color="#ff5c8a" />
            Health Insights
          </span>
          <div className="pop-mini-switch">
            {['1M', '6M', '1Y', 'All'].map((r) => (
              <button
                key={r}
                type="button"
                className={range === r ? 'active' : ''}
                onClick={() => setRange(r)}
              >
                {r}
              </button>
            ))}
          </div>
        </div>

        <div className="is-insight-grid">
          <div>
            <small>Health</small>
            <strong className="tabular" style={{ color: '#ff5c8a' }}>
              {insight.health}
            </strong>
          </div>
          <div>
            <small>Cycles</small>
            <strong className="tabular" style={{ color: '#64d2ff' }}>
              {insight.cycles}
            </strong>
          </div>
          <div>
            <small>Trend</small>
            <strong className="tabular">{insight.trend}</strong>
          </div>
          <div>
            <small>Pace</small>
            <strong className="tabular">{insight.pace}</strong>
          </div>
        </div>

        <div className="is-kv">
          <span>Est. to 80%</span>
          <strong className="tabular" style={{ color: '#5fd38d' }}>
            {insight.est}
          </strong>
        </div>

        <div className="is-divider" />

        <div className="is-shortcut-head">
          <Bell size={13} />
          <span>Smart alerts</span>
        </div>

        <div className="is-alert-rows">
          <button
            type="button"
            className={alerts.low ? 'on' : ''}
            onClick={() => setAlerts((a) => ({ ...a, low: !a.low }))}
          >
            <span>Low battery (unplugged &lt; 20%)</span>
            <span className={`pop-pill-toggle ${alerts.low ? 'on' : ''}`}>
              <span />
            </span>
          </button>
          <button
            type="button"
            className={alerts.thermal ? 'on' : ''}
            onClick={() => setAlerts((a) => ({ ...a, thermal: !a.thermal }))}
          >
            <span>Thermal warning (above 40°C)</span>
            <span className={`pop-pill-toggle ${alerts.thermal ? 'on' : ''}`}>
              <span />
            </span>
          </button>
          <button
            type="button"
            className={alerts.health ? 'on' : ''}
            onClick={() => setAlerts((a) => ({ ...a, health: !a.health }))}
          >
            <span>Health drop notification</span>
            <span className={`pop-pill-toggle ${alerts.health ? 'on' : ''}`}>
              <span />
            </span>
          </button>
        </div>
      </div>
    </div>
  )
}
