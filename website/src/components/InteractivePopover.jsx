import { useState, useMemo } from 'react'
import { motion, AnimatePresence } from 'framer-motion'
import {
  Zap,
  Activity,
  Wind,
  ThermometerSun,
  CircleMinus,
  Heart,
  RefreshCw,
  Thermometer,
  Monitor,
  Plane,
  Leaf,
  Moon,
  Flame,
  ArrowUpCircle,
} from 'lucide-react'

const PRESETS = [60, 70, 80, 90, 100]

const PROFILES = [
  { id: 'desk', label: 'Desk', limit: 80, sailing: true, icon: Monitor },
  { id: 'travel', label: 'Travel', limit: 100, topUp: true, icon: Plane },
  { id: 'preserve', label: 'Preserve', limit: 60, sailing: false, icon: Leaf },
  { id: 'focus', label: 'Focus', limit: 70, sailing: false, icon: Moon },
  { id: 'gaming', label: 'Gaming', limit: 85, sailing: true, icon: Flame },
]

const CHART_POINTS = {
  '2H': [62, 66, 71, 75, 78, 80, 80, 80, 80, 80],
  '6H': [44, 52, 61, 70, 77, 80, 80, 79, 80, 80],
  '12H': [88, 76, 65, 58, 52, 64, 76, 80, 80, 80],
}

const SESSION_WATTS = [58, 61, 62, 60, 56, 48, 37, 24, 14, 6]
const SESSION_TEMP = [28.4, 29.1, 30.2, 31.4, 32.1, 31.8, 30.9, 30.1, 29.6, 29.0]

export default function InteractivePopover() {
  const [tab, setTab] = useState('battery')
  const [range, setRange] = useState('6H')
  const [sessionMetric, setSessionMetric] = useState('watts')
  const [limit, setLimit] = useState(80)
  const [battery, setBattery] = useState(64)
  const [activeProfile, setActiveProfile] = useState('desk')
  const [topUp, setTopUp] = useState(false)
  const [sailing, setSailing] = useState(false)
  const [hot, setHot] = useState(false)
  const [discharge, setDischarge] = useState(false)

  const effectiveLimit = topUp ? 100 : limit

  const state = useMemo(() => {
    if (hot) {
      return { label: 'Cooling', color: '#ff6961', adapter: 12, system: 12, battery: 0, active: false, eta: null }
    }
    if (discharge) {
      return { label: 'Discharging', color: '#ff6961', adapter: 0, system: 14, battery: -14, active: false, eta: null }
    }
    if (sailing && battery >= effectiveLimit && effectiveLimit < 100) {
      return { label: 'Sailing', color: '#6cb4ff', adapter: 12, system: 12, battery: 0, active: false, eta: null }
    }
    if (battery >= effectiveLimit && effectiveLimit < 100) {
      return { label: 'Holding', color: '#f0b85c', adapter: 14, system: 14, battery: 0, active: false, eta: null }
    }
    if (battery >= 100 && effectiveLimit === 100) {
      return { label: 'Full', color: '#a3a3a3', adapter: 11, system: 11, battery: 0, active: false, eta: null }
    }
    const remaining = Math.max(4, Math.round((effectiveLimit - battery) * 1.4))
    return {
      label: topUp ? 'Top-Up' : 'Charging',
      color: topUp ? '#64d2ff' : '#5fd38d',
      adapter: 64,
      system: 12,
      battery: 52,
      active: true,
      eta: `~${remaining}m to ${effectiveLimit}%`,
    }
  }, [battery, effectiveLimit, sailing, hot, discharge, topUp])

  const applyProfile = (profile) => {
    setActiveProfile(profile.id)
    setDischarge(false)
    if (profile.topUp) {
      setTopUp(true)
    } else {
      setTopUp(false)
      setLimit(profile.limit)
      setSailing(Boolean(profile.sailing))
    }
  }

  const sliderPct = ((limit - 60) / 40) * 100

  // Sparkline for History tab
  const pts = CHART_POINTS[range].map((v) => Math.min(v, effectiveLimit === 100 ? v : effectiveLimit))
  const svgPoints = pts
    .map((v, i) => {
      const x = (i / (pts.length - 1)) * 260
      const y = 78 - (v / 100) * 68
      return `${x.toFixed(1)},${y.toFixed(1)}`
    })
    .join(' ')
  const areaPoints = `0,80 ${svgPoints} 260,80`

  // Session graph
  const sArr = sessionMetric === 'watts' ? SESSION_WATTS : SESSION_TEMP
  const sMin = sessionMetric === 'watts' ? 0 : 27
  const sMax = sessionMetric === 'watts' ? 70 : 34
  const sessionColor = sessionMetric === 'watts' ? '#5fd38d' : '#f0b85c'
  const sessionSvgPoints = sArr
    .map((v, i) => {
      const x = (i / (sArr.length - 1)) * 260
      const y = 62 - ((v - sMin) / (sMax - sMin)) * 52
      return `${x.toFixed(1)},${y.toFixed(1)}`
    })
    .join(' ')
  const sessionAreaPoints = `0,64 ${sessionSvgPoints} 260,64`

  return (
    <div className="pop-stage">
      {/* Realistic tiny macOS menu bar pill */}
      <div className="fake-menubar" aria-hidden="true">
        <span className="mb-left">
          <span></span>
          <span>Glide</span>
        </span>
        <span className="mb-pill tabular">
          <span className="mb-dot" style={{ background: state.color }} />
          {battery}%
          {state.active ? ` · ${state.battery}W` : ''}
        </span>
      </div>

      {/* Interactive Popover */}
      <div className="pop-shell" role="region" aria-label="Interactive Glide preview">
        {/* Tab switcher */}
        <div className="pop-tabs" role="tablist">
          <button
            type="button"
            role="tab"
            aria-selected={tab === 'battery'}
            className={tab === 'battery' ? 'active' : ''}
            onClick={() => setTab('battery')}
          >
            <Zap size={13} />
            Battery
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={tab === 'history'}
            className={tab === 'history' ? 'active' : ''}
            onClick={() => setTab('history')}
          >
            <Activity size={13} />
            History
          </button>
        </div>

        <AnimatePresence mode="wait">
          {tab === 'battery' ? (
            <motion.div
              key="battery"
              initial={{ opacity: 0, y: 6 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: -6 }}
              transition={{ duration: 0.18 }}
              className="pop-body"
            >
              {/* Main readout */}
              <div className="pop-readout-card">
                <button
                  type="button"
                  className="pop-percent-btn"
                  onClick={() => setBattery((b) => (b === 64 ? 80 : b === 80 ? 92 : 64))}
                  title="Click to cycle simulated battery level"
                >
                  <span className="pop-num tabular">{battery}</span>
                  <span className="pop-pct">%</span>
                </button>
                <div className="pop-status-stack">
                  <span className="pop-chip tabular" style={{ color: state.active ? state.color : '#a3a3a3' }}>
                    {state.eta ?? `${Math.abs(state.battery).toFixed(0)} W`}
                  </span>
                  <motion.span
                    key={state.label}
                    initial={{ opacity: 0, scale: 0.94 }}
                    animate={{ opacity: 1, scale: 1 }}
                    className="pop-chip"
                    style={{ color: state.color, backgroundColor: `${state.color}1e` }}
                  >
                    {state.label}
                  </motion.span>
                </div>
              </div>

              {/* Live Power Flow strip */}
              <div className="pop-flow tabular" aria-label="Live power flow">
                <span>
                  <small>Adapter</small>
                  <strong>{state.adapter}W</strong>
                </span>
                <span className="pop-flow-sep" />
                <span>
                  <small>System</small>
                  <strong>{state.system}W</strong>
                </span>
                <span className="pop-flow-sep" />
                <span>
                  <small>Battery</small>
                  <strong style={{ color: state.battery > 0 ? '#5fd38d' : state.battery < 0 ? '#ff6961' : '#a3a3a3' }}>
                    {state.battery > 0 ? `+${state.battery}W` : `${state.battery}W`}
                  </strong>
                </span>
              </div>

              {/* Bar */}
              <div className="pop-bar-wrap">
                <div className="pop-bar">
                  <div
                    className="pop-bar-fill"
                    style={{ width: `${battery}%`, backgroundColor: state.color }}
                  />
                  <div className="pop-bar-pin" style={{ left: `${effectiveLimit}%` }} />
                </div>
                <div className="pop-bar-meta tabular">
                  <span>{hot ? '38.4°C' : '31.2°C'}</span>
                  <span>Limit {effectiveLimit}%</span>
                </div>
              </div>

              {/* 5 centered profiles (3 + 2) */}
              <div className="pop-profiles">
                <div className="pop-profile-row top">
                  {PROFILES.slice(0, 3).map((p) => {
                    const Icon = p.icon
                    return (
                      <button
                        key={p.id}
                        type="button"
                        className={activeProfile === p.id ? 'active' : ''}
                        onClick={() => applyProfile(p)}
                      >
                        <Icon size={11} />
                        {p.label}
                      </button>
                    )
                  })}
                </div>
                <div className="pop-profile-row bottom">
                  {PROFILES.slice(3).map((p) => {
                    const Icon = p.icon
                    return (
                      <button
                        key={p.id}
                        type="button"
                        className={activeProfile === p.id ? 'active' : ''}
                        onClick={() => applyProfile(p)}
                      >
                        <Icon size={11} />
                        {p.label}
                      </button>
                    )
                  })}
                </div>
              </div>

              {/* Limit slider */}
              <div className="pop-limit-card">
                <div className="pop-limit-top">
                  <span>Charge Limit</span>
                  <span className="tabular" style={{ color: '#5fd38d', fontWeight: 600 }}>
                    {effectiveLimit}%
                  </span>
                </div>
                <div className="pop-slider">
                  <div className="pop-slider-track">
                    <div
                      className="pop-slider-fill"
                      style={{ width: `${Math.max(10, topUp ? 100 : sliderPct)}%` }}
                    />
                  </div>
                  <input
                    type="range"
                    min={60}
                    max={100}
                    step={5}
                    value={effectiveLimit}
                    onChange={(e) => {
                      setTopUp(false)
                      setLimit(Number(e.target.value))
                    }}
                    aria-label="Charge limit percentage"
                  />
                </div>
                <div className="pop-presets">
                  {PRESETS.map((p) => (
                    <button
                      key={p}
                      type="button"
                      className={!topUp && limit === p ? 'active tabular' : 'tabular'}
                      onClick={() => {
                        setTopUp(false)
                        setLimit(p)
                      }}
                    >
                      {p}%
                    </button>
                  ))}
                </div>
                {limit < 100 && (
                  <button
                    type="button"
                    className={`pop-topup-btn ${topUp ? 'active' : ''}`}
                    onClick={() => setTopUp((v) => !v)}
                  >
                    <ArrowUpCircle size={12} />
                    {topUp ? `Cancel Top-Up · Back to ${limit}%` : 'Charge to 100% once'}
                  </button>
                )}
              </div>

              {/* Toggles */}
              <div className="pop-toggle-list">
                <SwitchRow
                  icon={Wind}
                  color="#6cb4ff"
                  label="Sailing Mode"
                  sub={sailing ? `${Math.max(20, limit - 5)}–${limit}%` : 'Custom hysteresis'}
                  checked={sailing}
                  onChange={() => setSailing((v) => !v)}
                />
                <SwitchRow
                  icon={ThermometerSun}
                  color="#f0b85c"
                  label="Heat Protection"
                  sub="Pause above 35°C"
                  checked={hot}
                  onChange={() => setHot((v) => !v)}
                />
                <SwitchRow
                  icon={CircleMinus}
                  color="#ff6961"
                  label="Force Discharge"
                  sub="Run on battery"
                  checked={discharge}
                  onChange={() => setDischarge((v) => !v)}
                />
              </div>
            </motion.div>
          ) : (
            <motion.div
              key="history"
              initial={{ opacity: 0, y: 6 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: -6 }}
              transition={{ duration: 0.18 }}
              className="pop-body"
            >
              <div className="pop-range-pills">
                {['2H', '6H', '12H'].map((r) => (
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

              <div className="pop-chart-card">
                <div className="pop-limit-top">
                  <span>Battery Level</span>
                  <span className="tabular" style={{ color: '#5fd38d', fontWeight: 600 }}>
                    {pts[pts.length - 1]}%
                  </span>
                </div>
                <svg viewBox="0 0 260 82" className="pop-chart-svg">
                  <defs>
                    <linearGradient id="popGrad" x1="0" y1="0" x2="0" y2="1">
                      <stop offset="0%" stopColor="#5fd38d" stopOpacity="0.28" />
                      <stop offset="100%" stopColor="#5fd38d" stopOpacity="0" />
                    </linearGradient>
                  </defs>
                  <line
                    x1="0"
                    x2="260"
                    y1={78 - (effectiveLimit / 100) * 68}
                    y2={78 - (effectiveLimit / 100) * 68}
                    stroke="rgba(255,255,255,0.18)"
                    strokeDasharray="3 4"
                  />
                  <polygon points={areaPoints} fill="url(#popGrad)" />
                  <polyline
                    points={svgPoints}
                    fill="none"
                    stroke="#5fd38d"
                    strokeWidth="2.2"
                    strokeLinejoin="round"
                    strokeLinecap="round"
                  />
                </svg>
              </div>

              {/* Charging session curve */}
              <div className="pop-chart-card">
                <div className="pop-limit-top">
                  <span className="pop-live-label">
                    Charging Session <em>LIVE</em>
                  </span>
                  <div className="pop-mini-switch">
                    <button
                      type="button"
                      className={sessionMetric === 'watts' ? 'active' : ''}
                      onClick={() => setSessionMetric('watts')}
                    >
                      W
                    </button>
                    <button
                      type="button"
                      className={sessionMetric === 'temp' ? 'active' : ''}
                      onClick={() => setSessionMetric('temp')}
                    >
                      °C
                    </button>
                  </div>
                </div>
                <div className="pop-session-meta tabular">24% → 80% · 38m · peak 32.1°C</div>
                <svg viewBox="0 0 260 66" className="pop-chart-svg">
                  <defs>
                    <linearGradient id="sessionGrad" x1="0" y1="0" x2="0" y2="1">
                      <stop offset="0%" stopColor={sessionColor} stopOpacity="0.28" />
                      <stop offset="100%" stopColor={sessionColor} stopOpacity="0" />
                    </linearGradient>
                  </defs>
                  <polygon points={sessionAreaPoints} fill="url(#sessionGrad)" />
                  <polyline
                    points={sessionSvgPoints}
                    fill="none"
                    stroke={sessionColor}
                    strokeWidth="2"
                    strokeLinejoin="round"
                    strokeLinecap="round"
                  />
                </svg>
              </div>

              <div className="pop-stats-card">
                <div>
                  <span>
                    <RefreshCw size={13} color="#64d2ff" />
                    Cycle Count
                  </span>
                  <strong className="tabular">479</strong>
                </div>
                <div>
                  <span>
                    <Heart size={13} color="#ff5c8a" />
                    Battery Health
                  </span>
                  <strong className="tabular">89%</strong>
                </div>
                <div>
                  <span>
                    <Thermometer size={13} color="#f0b85c" />
                    Temperature
                  </span>
                  <strong className="tabular">{hot ? '38.4°C' : '31.2°C'}</strong>
                </div>
              </div>
            </motion.div>
          )}
        </AnimatePresence>
      </div>
    </div>
  )
}

function SwitchRow({ icon: Icon, color, label, sub, checked, onChange }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      className="pop-switch"
      onClick={onChange}
    >
      <span className="pop-switch-left">
        <span className="pop-sw-icon" style={{ color, backgroundColor: `${color}1c` }}>
          <Icon size={13} />
        </span>
        <span className="pop-sw-copy">
          <strong>{label}</strong>
          <small>{sub}</small>
        </span>
      </span>
      <span className={`pop-pill-toggle ${checked ? 'on' : ''}`}>
        <span />
      </span>
    </button>
  )
}
