const screenEl = document.querySelector('#screen')
const scenes = {
  music: ['Music', 'Play the first song', 'Blue hour is playing.'],
  notes: ['Notes', 'Type “Pick up the books at four”', 'The sentence was typed into Notes.'],
  label: ['Music', 'Point to Search', 'The search field is highlighted.']
}
const buttons = document.querySelectorAll('[data-scene][aria-pressed]')
const note = document.querySelector('#note')
// Use the rendered control so the cursor follows both layouts.
function aim() {
  const target = {music: '.play', notes: '#note', label: '.search'}[screenEl.dataset.scene]
  const rect = screenEl.querySelector(target).getBoundingClientRect()
  const screen = screenEl.getBoundingClientRect()
  const x = rect.x - screen.x + (target === '#note' ? rect.height * .85 : rect.width / 2)
  const y = rect.y - screen.y + rect.height / 2
  screenEl.style.setProperty('--x', x + 'px')
  screenEl.style.setProperty('--y', y + 'px')
}
new ResizeObserver(aim).observe(screenEl)

const statusLine = document.querySelector('#demo-status')
let current = 'music'
let timer
function play(scene) {
  clearTimeout(timer)
  current = scene
  const [app, command, result] = scenes[scene]
  const instant = matchMedia('(prefers-reduced-motion: reduce)').matches
  screenEl.classList.remove('running','done')
  screenEl.dataset.scene = scene
  buttons.forEach(b => b.setAttribute('aria-pressed', String(b.dataset.scene === scene)))
  document.querySelector('#appname').textContent = app
  document.querySelector('#command').textContent = '“' + command.replace(/[“”]/g,'') + '”'
  note.textContent = ''
  statusLine.textContent = ''
  const text = 'Pick up the books at four'
  const finish = () => {
    screenEl.classList.remove('running')
    screenEl.classList.add('done')
    statusLine.textContent = result
  }
  const advance = () => {
    if (scene === 'notes') {
      note.textContent = instant ? text : text.slice(0,note.textContent.length + 1)
      if (note.textContent !== text) {
        timer = setTimeout(advance, 36)
        return
      }
    }
    finish()
  }
  aim()
  if (instant) return advance()
  timer = setTimeout(() => {
    screenEl.classList.add('running')
    timer = setTimeout(advance, 930)
  }, 220)
}
const observer = new IntersectionObserver(entries => {
  if (entries.some(entry => entry.intersectionRatio >= .4)) {
    observer.disconnect()
    play(current)
  }
}, {threshold:.4})
observer.observe(screenEl)
buttons.forEach(button => button.addEventListener('click', () => { observer.disconnect(); play(button.dataset.scene) }))
document.querySelector('#replay').addEventListener('click', () => play(current))
document.querySelector('.watch').addEventListener('click', () => {
  observer.disconnect()
  observer.observe(screenEl)
})

const copy = document.querySelector('#copy')
let restore
copy.addEventListener('click', async () => {
  const code = document.querySelector('#commands')
  try {
    await navigator.clipboard.writeText(code.textContent)
    copy.classList.add('copied')
    copy.querySelector('span').textContent = 'Copied'
  } catch {
    const range = document.createRange()
    range.selectNodeContents(code)
    const selection = getSelection()
    selection.removeAllRanges()
    selection.addRange(range)
    copy.querySelector('span').textContent = 'Select and copy'
  }
  clearTimeout(restore)
  restore = setTimeout(() => { copy.classList.remove('copied'); copy.querySelector('span').textContent = 'Copy commands' }, 2300)
})

// The signal is artwork. No audio is recorded by the website.
const wave = document.querySelector('.signal')
for (let i = 0; i <= 112; i++) {
  const x = i * 5
  const volume = (0.3 + 0.7 * Math.abs(Math.sin(i * 0.26))) * (0.8 + Math.sin(i * 1.3) * 0.2)
  const amp = 4 + 70 * volume * Math.pow(Math.sin(i * 0.061 + 0.54), 2)
  const bar = document.createElementNS('http://www.w3.org/2000/svg', 'path')
  bar.setAttribute('d', 'M' + x + ' ' + (80 - amp) + 'v' + 2 * amp)
  bar.setAttribute('stroke', 'hsl(' + (198 + i * 0.33) + ' 94% 63%)')
  bar.setAttribute('stroke-linecap', 'round')
  bar.setAttribute('stroke-width', '2.4')
  wave.append(bar)
}

const providers = {
  apple: 'Choose Apple Intelligence for on-device planning on a supported Mac with Apple Intelligence enabled.',
  claude: 'Sign in to Claude Code and select Claude in Personal AI. You decide whether to include screenshots.',
  codex: 'Sign in to Codex with your ChatGPT account, then choose ChatGPT in Personal AI.',
  ollama: 'Run a model locally with Ollama and choose it in Personal AI. Your model can run without a cloud account.',
  antigravity: 'Connect your signed-in Antigravity command-line tool from Personal AI to plan actions on your Mac.',
  opencode: 'Use the OpenCode command-line tool with the model and provider you already have configured.'
}
const modelInfo = document.querySelector('#model-info')
const overview = modelInfo.textContent
const dock = document.querySelector('.dock')
const modelName = document.querySelector('.model-name')
let selected = null
function displayName(button) {
  modelName.textContent = button?.getAttribute('aria-label') || ''
}
for (const button of dock.querySelectorAll('button')) {
  button.addEventListener('click', () => {
    selected?.setAttribute('aria-pressed', 'false')
    selected = selected === button ? null : button
    selected?.setAttribute('aria-pressed', 'true')
    displayName(selected)
    modelInfo.textContent = selected ? providers[selected.dataset.model] : overview
  })
  button.addEventListener('pointerenter', () => displayName(button))
  button.addEventListener('focus', () => displayName(button))
  button.addEventListener('blur', () => displayName(selected))
}
dock.addEventListener('pointerleave', () => displayName(selected))
