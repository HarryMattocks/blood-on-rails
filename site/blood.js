// Blood that runs, in flat red. A drop gathers at the edge, breaks free, slides, thins out and
// sticks until more blood reaches it. Without JavaScript the plain shapes in .blood stay.
const calm = matchMedia("(prefers-reduced-motion: reduce)")
const rand = (a, b) => a + Math.random() * (b - a)
const wander = (y, ph) => (Math.sin(y * .017 + ph) + .5 * Math.sin(y * .041 + ph * 2.3)) * 1.5 * Math.min(1, y / 90)

class Blood {
  constructor(host) {
    this.host = host; this.dark = !!host.closest(".dark")
    this.canvas = document.createElement("canvas"); this.pen = this.canvas.getContext("2d")
    host.append(this.canvas); host.classList.add("wet"); this.fit()
  }

  // Text keeps its place: a drip above a word stops short of it.
  fit() {
    const box = this.host.getBoundingClientRect(), W = box.width
    if (W === this.W) return
    this.W = W; this.H = box.height; this.time = 0
    const css = getComputedStyle(this.host)
    this.red = css.color; this.band = parseFloat(css.getPropertyValue("--band")) || 14
    this.scale = Math.min(devicePixelRatio || 1, 3)
    this.canvas.width = Math.round(W * this.scale); this.canvas.height = Math.round(this.H * this.scale)
    const words = [...this.host.parentElement.querySelectorAll("nav a, h1, h2, p, .start, figure, table")].flatMap(el => {
      const r = document.createRange(); r.selectNodeContents(el)
      return el.matches(".start, figure") ? [el.getBoundingClientRect()] : [...r.getClientRects()]
    }).map(r => ({ l: r.left - box.left - 20, r: r.right - box.left + 20, y: r.top - box.top - 26 }))
    const n = Math.max(8, Math.round(W / 58)), gap = W / n
    this.falls = []
    this.drips = Array.from({ length: n }, (_, i) => {
      const x = Math.min(W - 10, Math.max(10, (i + .5 + rand(-.38, .38)) * gap))
      const below = words.filter(w => x > w.l && x < w.r).map(w => w.y)
      const w = rand(2.2, 4.8), rim = this.rim(x)
      const reach = rim + 24 + Math.random() ** 1.4 * (this.dark ? 210 : 340)
      const max = Math.min(reach, this.H * .6, ...below.map(y => rim + (y - rim) * rand(.4, 1)))
      return { x, w, max, ph: rand(0, 6.3), open: !below.length, film: w, len: rim - w * 1.5, v: 0, r: w,
        wait: rand(0, 9), feed: rand(.8, 1.7), bead: 0, br: 0, bv: 0, next: rand(3, 9) }
    }).filter(d => d.max > this.rim(d.x) + 12)
    const lead = calm.matches || stopped ? 30 : 9
    for (let t = 0; t < lead; t += 1 / 60) this.step(1 / 60)
    if (lead > 9) this.falls = []
    this.draw()
  }

  rim(x) { return this.band + this.band * (.22 * Math.sin(x * .011 + 1) + .13 * Math.sin(x * .029 + 4)) }

  step(dt) {
    for (const d of this.drips) {
      if ((d.wait -= dt) > 0) continue
      const end = d.len >= d.max
      d.r += d.feed * dt * (end ? .35 : 1) * (d.go ? .3 : 1)
      if (!d.go && !end && d.r > d.w * 2) d.go = true
      // The heavier the head, the faster it runs. What it leaves behind lightens it until it sticks.
      const pull = d.go ? 6 + 95 * (d.r / d.w - 1) ** 2 : end ? 0 : 1.2
      d.v += (pull - d.v) * Math.min(1, dt * (pull > d.v ? 1.8 : 4))
      d.len = Math.min(d.max, d.len + d.v * dt)
      d.r -= d.v * dt * d.w * .0085
      if (d.go && (d.r < d.w * 1.3 || d.len >= d.max)) { d.go = false; d.feed = rand(.5, 1.5) }
      // The track drains thin once the head has passed.
      d.film += (d.w * (d.br ? .85 : .55) - d.film) * dt * .12
      if (d.r > d.w * 2.3) {
        if (d.open && !d.hang) d.hang = .001
        if (!d.open) d.r = d.w * 2.3
      }
      // At the end of its run the drop hangs, stretches its neck and lets go.
      if (d.hang) {
        d.hang += dt * (.35 + d.hang * 1.6); d.r = Math.min(d.r, d.w * 2.4)
        if (d.hang >= 1) {
          this.falls.push({ x: d.x + wander(d.len, d.ph), y: d.len + d.r * 2.2, r: d.r * .82, v: 40 })
          d.hang = 0; d.r = d.w * 1.15; d.snap = 1
        }
      }
      if (d.snap) d.snap = Math.max(0, d.snap - dt * 5)
      // Fresh blood runs down the wet track and joins the head.
      if (d.br) {
        d.bv += (70 + d.bead * .35 - d.bv) * dt * 1.4; d.bead += d.bv * dt
        if (d.bead > d.len - d.r) { d.r += d.br * .55; d.br = 0; d.next = rand(4, 12) }
      } else if (d.len > this.rim(d.x) + 50 && (d.next -= dt) < 0) { d.bead = this.rim(d.x) - 6; d.br = d.w * rand(.7, 1.1); d.bv = 0 }
    }
    for (const f of this.falls) { f.v += 1500 * dt; f.y += f.v * dt }
    this.falls = this.falls.filter(f => f.y < this.H + 60)
  }

  // Half the width of a drip at height y: a flare out of the pool, a thin track, a heavy head.
  half(d, y, rim, tip) {
    const hang = d.hang || 0, out = Math.min(1, Math.max(0, (d.len - rim + 8) / 34))
    const film = d.film * (1.15 - .3 * y / d.len)
    let h = film + 15 * out * Math.exp(-Math.max(0, y - rim + 5) / (5 + 7 * out))
    if (d.br) { const q = (y - d.bead) / (d.br * (y < d.bead ? 5 : 2)); h += d.br * Math.exp(-q * q) }
    if (y > tip) return d.r * Math.sqrt(Math.max(0, 1 - ((y - tip) / d.r) ** 2))
    const s = (tip - y) / (d.r * (3.1 + 1.6 * hang))
    if (s < 1) { const k = (.5 + .5 * Math.cos(Math.PI * s)) ** (1 + hang * 1.4); h = Math.max(h * (1 - k) + d.r * k, 0) }
    if (hang && s > .45 && s < 1.6) h *= 1 - .75 * hang * hang * Math.sin(Math.PI * (s - .45) / 1.15)
    return h
  }

  draw() {
    const c = this.pen, W = this.W
    c.setTransform(this.scale, 0, 0, this.scale, 0, 0); c.clearRect(0, 0, W, this.H); c.fillStyle = this.red
    c.beginPath(); c.moveTo(0, 0)
    for (let x = 0; x <= W + 6; x += 6) c.lineTo(x, this.rim(x))
    c.lineTo(W + 6, 0); c.fill()
    for (const d of this.drips) {
      const rim = this.rim(d.x), tip = d.len + d.r * 1.5 * (d.hang || 0) - d.r * .6 * (d.snap || 0), end = tip + d.r
      if (end < rim - 4) continue
      const left = [], top = Math.max(0, rim - 7)
      for (let y = top; y < tip; y += 2.5) left.push([y, this.half(d, y, rim, tip)])
      for (let a = 0; a <= 8; a++) { const t = a / 8 * Math.PI / 2; left.push([tip + d.r * Math.sin(t), d.r * Math.cos(t)]) }
      c.beginPath()
      left.forEach(([y, h], i) => c[i ? "lineTo" : "moveTo"](d.x + wander(Math.min(y, tip), d.ph) - h, y))
      left.reverse().forEach(([y, h]) => c.lineTo(d.x + wander(Math.min(y, tip), d.ph) + h, y))
      c.fill()
    }
    for (const f of this.falls) {
      const tail = f.r * (1.5 + Math.min(2.2, f.v / 420)), r = f.r * (1 - Math.min(.2, f.v / 5000))
      c.beginPath(); c.moveTo(f.x, f.y - tail)
      c.bezierCurveTo(f.x + r * .25, f.y - tail * .55, f.x + r, f.y - r * .7, f.x + r, f.y)
      c.arc(f.x, f.y, r, 0, Math.PI)
      c.bezierCurveTo(f.x - r, f.y - r * .7, f.x - r * .25, f.y - tail * .55, f.x, f.y - tail); c.fill()
    }
  }
}

let stopped = false, last = 0, frame = 0
const button = document.querySelector(".stop")

document.fonts.ready.then(() => {
  const all = [...document.querySelectorAll(".blood")].map(h => new Blood(h))
  const tick = now => {
    // A slow device draws fewer frames, but the blood still runs at its real speed.
    const gone = Math.min(.25, (now - last) / 1000 || 0), n = Math.ceil(gone * 60); last = now
    const live = all.filter(b => b.seen)
    for (const b of live) { for (let i = 0; i < n; i++) b.step(gone / n); b.draw() }
    frame = live.length ? requestAnimationFrame(tick) : 0
  }
  const wake = () => { if (!frame && !stopped && !calm.matches) { last = performance.now(); frame = requestAnimationFrame(tick) } }
  const rest = () => { cancelAnimationFrame(frame); frame = 0 }
  const eye = new IntersectionObserver(es => { es.forEach(e => { all.find(b => b.host === e.target).seen = e.isIntersecting }); wake() })
  all.forEach(b => eye.observe(b.host))
  new ResizeObserver(() => all.forEach(b => b.fit())).observe(document.body)
  const offer = () => { button.hidden = calm.matches; calm.matches ? rest() : wake() }
  calm.addEventListener("change", offer); offer()
  button.onclick = () => { stopped = !stopped; button.textContent = stopped ? "Start the bleeding" : "Stop the bleeding"; stopped ? rest() : wake() }
})
