const buttons = document.querySelectorAll('[data-scene][aria-pressed]')
const checklist = document.querySelector('#checklist-demo')
const task = document.querySelector('#trail-task')
const taskInputs = [...checklist.querySelectorAll('.task-text')]
const taskChecks = [...checklist.querySelectorAll('.task-check')]
const annotation = document.querySelector('#annotation-demo')
const annotationPhrase = document.querySelector('#annotation-phrase')
const download = document.querySelector('#hero-download')
const statusLine = document.querySelector('#demo-status')
const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)')
const scenarios = {
  circle: ['Circle the sun', 'The sun is circled.'],
  write: ['Write “Golden hour”', '“Golden hour” is written over the landscape.'],
  point: ['Point to Download', 'The Download for Mac button is highlighted.']
}
let current = 'checklist'
let timer

function stopDemo() {
  clearTimeout(timer)
  checklist.classList.remove('running')
  annotation.classList.remove('running')
  download.classList.remove('pointed')
}

function runChecklist() {
  const finish = () => {
    task.checked = true
    checklist.classList.remove('running')
    statusLine.textContent = 'The second item is checked off.'
  }
  if (reducedMotion.matches) {
    finish()
  } else {
    task.checked = false
    void checklist.offsetWidth
    checklist.classList.add('running')
    timer = setTimeout(finish, 1300)
  }
}

function play(scene) {
  stopDemo()
  current = scene
  statusLine.textContent = ''
  buttons.forEach(button => button.setAttribute('aria-pressed', String(button.dataset.scene === scene)))
  checklist.hidden = scene !== 'checklist'
  annotation.hidden = scene === 'checklist'
  if (scene === 'checklist') {
    runChecklist()
    return
  }
  const [phrase, result] = scenarios[scene]
  annotation.dataset.demo = scene
  annotationPhrase.textContent = phrase
  void annotation.offsetWidth
  annotation.classList.add('running')
  if (scene === 'point') {
    download.classList.add('pointed')
    download.scrollIntoView({block:'center', behavior:reducedMotion.matches ? 'instant' : 'smooth'})
  }
  statusLine.textContent = result
  timer = setTimeout(() => {
    annotation.classList.remove('running')
    download.classList.remove('pointed')
  }, scene === 'point' ? 2200 : 1300)
}

document.querySelector('.watch').addEventListener('click', () => play('checklist'))

buttons.forEach(button => button.addEventListener('click', () => play(button.dataset.scene)))
document.querySelector('#replay').addEventListener('click', () => play(current))
document.querySelector('#checklist-command').addEventListener('click', () => play('checklist'))
document.querySelector('#annotation-command').addEventListener('click', () => play(current))
taskChecks.forEach(checkbox => checkbox.addEventListener('change', () => {
  stopDemo()
}))
taskInputs[1].addEventListener('input', () => {
  checklist.querySelector('.checklist-phrase').textContent =
    taskInputs[1].value === taskInputs[1].defaultValue ? 'Check off the trail map' : 'Check off the second task'
})

const copyList = document.querySelector('#copy-list')
const copyLabel = copyList.querySelector('span')
let restoreCopyLabel
copyList.addEventListener('click', async () => {
  const lines = taskInputs.map((input, index) => `-${taskChecks[index].checked ? ' [x]' : ' [ ]'} ${input.value}`)
  try {
    await navigator.clipboard.writeText(lines.join('\n'))
    copyLabel.textContent = 'Copied'
    statusLine.textContent = 'Packing list copied.'
  } catch {
    copyLabel.textContent = 'Copy failed'
    statusLine.textContent = 'Could not copy the packing list.'
  }
  clearTimeout(restoreCopyLabel)
  restoreCopyLabel = setTimeout(() => { copyLabel.textContent = 'Copy' }, 2200)
})

const guidesMenu = document.querySelector('.guides-menu')
document.addEventListener('click', event => {
  if (!guidesMenu.contains(event.target)) guidesMenu.open = false
})
guidesMenu.addEventListener('keydown', event => {
  if (event.key === 'Escape' && guidesMenu.open) {
    guidesMenu.open = false
    guidesMenu.querySelector('summary').focus()
  }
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
