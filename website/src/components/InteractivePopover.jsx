import { useState, useMemo } from 'react'
import { motion, AnimatePresence } from 'framer-motion'
import { Zap, Activity, Wind, ThermometerSun, CircleMinus, Heart, RefreshCw, Thermometer } from 'lucide-react'

const PRESETS = [60, 70, 80, 90, 100]

const CHART_POINTS = {
  '2H': [62, 66, 71, 75, 78, 80, 80, 80, 80, 80],
  '6H': [44, 52, 61, 70, 77, 80, 80, 79, 80, 80],
  '12H': [88, 76, 65, 58, 52, 64, 76, 80, 80, 80],
}

export default function InteractivePopover() {
  const [tab, setTab] = useState('battery')
  const [range, setRange] = useState('6H')
  const [limit, setLimit] = useState(80)
  const [battery, setBattery] = useState(80)
  const [sailing, setSailing] = useState(false)
  const [hot, setHot] = useState(false)
  const [discharge, setDischarge] = useState(false)

  const state = useMemo(() => {
    if (hot) return { label: 'Cooling', color: '#ff6961', watts: '0.0 W', active: false }
    if (discharge) return { label: 'Discharging', color: '#ff6961', watts: '14.2 W', active: false }
    if (sailing && battery >= limit && limit < 100)
      return { label: 'Sailing', color: '#6cb4ff', watts: '0.0 W', active: false }
    if (battery >= limit && limit < 100)
      return { label: 'Holding', color: '#f0b85c', watts: '0.0 W', active: false }
    if (battery >= 100 && limit === 100)
      return { label: 'Full', color: '#a3a3a3', watts: '0.0 W', active: false }
    return { label: 'Charging', color: '#5fd38d', watts: '52.4 W', active: true }
  }, [battery, limit, sailing, hot, discharge])

  const sliderPct = ((limit - 60) / 40) * 100

  // Mini SVG sparkline for the History tab
  const pts = CHART_POINTS[range].map((v) => Math.min(v, limit === 100 ? v : limit))
  const svgPoints = pts
    .map((v, i) => {
      const x = (i / (pts.length - 1)) * 260
      const y = 96 - (v / 100) * 86
      return `${x.toFixed(1)},${y.toFixed(1)}`
    })
    .join(' ')
  const areaPoints = `0,98 ${svgPoints} 260,98`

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
                  onClick={() => setBattery((b) => (b === 80 ? 64 : b === 64 ? 92 : 80))}
                  title="Click to cycle simulated battery level"
                >
                  <span className="pop-num tabular">{battery}</span>
                  <span className="pop-pct">%</span>
                </button>
                <div className="pop-status-stack">
                  <span className="pop-chip tabular" style={{ color: state.active ? '#5fd38d' : '#a3a3a3' }}>
                    {state.watts}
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

              {/* Bar */}
              <div className="pop-bar-wrap">
                <div className="pop-bar">
                  <div
                    className="pop-bar-fill"
                    style={{ width: `${battery}%`, backgroundColor: state.color }}
                  />
                  <div className="pop-bar-pin" style={{ left: `${limit}%` }} />
                </div>
                <div className="pop-bar-meta tabular">
                  <span>{hot ? '38.4°C' : '31.2°C'}</span>
                  <span>Limit {limit}%</span>
                </div>
              </div>

              {/* Limit slider */}
              <div className="pop-limit-card">
                <div className="pop-limit-top">
                  <span>Charge Limit</span>
                  <span className="tabular" style={{ color: '#5fd38d', fontWeight: 600 }}>
                    {limit}%
                  </span>
                </div>
                <div className="pop-slider">
                  <div className="pop-slider-track">
                    <div
                      className="pop-slider-fill"
                      style={{ width: `${Math.max(10, sliderPct)}%` }}
                    />
                  </div>
                  <input
                    type="range"
                    min={60}
                    max={100}
                    step={5}
                    value={limit}
                    onChange={(e) => setLimit(Number(e.target.value))}
                    aria-label="Charge limit percentage"
                  />
                </div>
                <div className="pop-presets">
                  {PRESETS.map((p) => (
                    <button
                      key={p}
                      type="button"
                      className={limit === p ? 'active tabular' : 'tabular'}
                      onClick={() => setLimit(p)}
                    >
                      {p}%
                    </button>
                  ))}
                </div>
              </div>

              {/* Toggles */}
              <div className="pop-toggle-list">
                <SwitchRow
                  icon={Wind}
                  color="#6cb4ff"
                  label="Sailing Mode"
                  sub={sailing ? `${Math.max(20, limit - 5)}–${limit}%` : 'Avoid micro-charging'}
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
                <svg viewBox="0 0 260 100" className="pop-chart-svg">
                  <defs>
                    <linearGradient id="popGrad" x1="0" y1="0" x2="0" y2="1">
                      <stop offset="0%" stopColor="#5fd38d" stopOpacity="0.28" />
                      <stop offset="100%" stopColor="#5fd38d" stopOpacity="0" />
                    </linearGradient>
                  </defs>
                  <line
                    x1="0"
                    x2="260"
                    y1={96 - (limit / 100) * 86}
                    y2={96 - (limit / 100) * 86}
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
