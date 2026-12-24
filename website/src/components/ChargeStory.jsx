import { useState, useRef } from 'react'
import { motion, useScroll, useTransform, useSpring } from 'framer-motion'

const LIMITS = [60, 70, 80, 90, 100]

function getWearLabel(limit) {
  if (limit <= 60) return { label: 'Minimal wear', note: 'Best if plugged in all week', color: '#5fd38d' }
  if (limit <= 70) return { label: 'Very low wear', note: 'Great balance for desk setups', color: '#5fd38d' }
  if (limit <= 80) return { label: 'Low wear', note: 'Sweet spot for everyday use', color: '#9ed9a5' }
  if (limit <= 90) return { label: 'Moderate wear', note: 'Extra buffer for long days out', color: '#f0b85c' }
  return { label: 'Full stress', note: 'Use when travelling', color: '#ff6961' }
}

export default function ChargeStory() {
  const [ceiling, setCeiling] = useState(80)
  const ref = useRef(null)

  const { scrollYProgress } = useScroll({
    target: ref,
    offset: ['start end', 'end start'],
  })
  const smooth = useSpring(scrollYProgress, { stiffness: 110, damping: 24 })
  const draw = useTransform(smooth, [0.12, 0.55], [0, 1])

  // SVG Y coordinate: 100% -> 18, 60% -> 108, 20% -> 198
  const yFor = (pct) => 198 - ((pct - 20) / 80) * 180
  const yCap = yFor(ceiling)
  const xTurn = 210 + ((ceiling - 60) / 40) * 110
  const capPath = `M 24 198 C 110 194, ${xTurn - 65} ${yCap + 18}, ${xTurn} ${yCap} L 696 ${yCap}`
  const fullPath = 'M 24 198 C 110 194, 240 42, 330 18 L 696 18'

  const info = getWearLabel(ceiling)

  return (
    <section ref={ref} className="curve-section">
      <div className="container">
        <div className="curve-head">
          <h2>Pick your own limit.</h2>
          <div className="curve-picker" role="group" aria-label="Choose charge limit">
            {LIMITS.map((val) => (
              <button
                key={val}
                type="button"
                className={ceiling === val ? 'active tabular' : 'tabular'}
                onClick={() => setCeiling(val)}
              >
                {val}%
              </button>
            ))}
          </div>
        </div>

        <div className="curve-card">
          <div className="curve-readout">
            <span className="curve-big tabular">
              {ceiling}
              <span>%</span>
            </span>
            <div className="curve-meta">
              <strong style={{ color: info.color }}>{info.label}</strong>
              <span>{info.note}</span>
            </div>
          </div>

          <svg viewBox="0 0 720 220" className="curve-svg" fill="none" aria-label="Charge curve comparison">
            <line x1="24" y1="18" x2="696" y2="18" stroke="rgba(255,255,255,0.08)" strokeDasharray="3 6" />
            <line x1="24" y1={yCap} x2="696" y2={yCap} stroke="rgba(255,255,255,0.16)" />
            <line x1="24" y1="198" x2="696" y2="198" stroke="rgba(255,255,255,0.08)" />

            <text x="694" y="13" textAnchor="end" className="curve-label">
              100%
            </text>
            <text x="694" y={yCap - 7} textAnchor="end" className="curve-label bright">
              {ceiling}%
            </text>

            {/* Default 100% curve */}
            {ceiling < 100 && (
              <path
                d={fullPath}
                stroke="rgba(255, 105, 97, 0.35)"
                strokeWidth="1.5"
                strokeDasharray="4 6"
              />
            )}

            {/* Selected Glide curve */}
            <motion.path
              d={capPath}
              stroke={info.color}
              strokeWidth="2.6"
              strokeLinecap="round"
              style={{ pathLength: draw }}
              animate={{ d: capPath }}
              transition={{ duration: 0.35, ease: [0.19, 1, 0.22, 1] }}
            />
          </svg>
        </div>
      </div>
    </section>
  )
}
