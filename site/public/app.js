const screenEl = document.querySelector('#screen')
const scenes = {
  music: ['Music', 'Play the first song', 'Blue hour is playing.'],
  notes: ['Notes', 'Type “Pick up the books at four”', 'The sentence was typed into Notes.'],
  label: ['Music', 'Point to Search', 'The search field is highlighted.']
}
const buttons = document.querySelectorAll('[data-scene][aria-pressed]')
const note = document.querySelector('#note')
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
  if (instant) return advance()
  timer = setTimeout(() => {
    screenEl.classList.add('running')
    timer = setTimeout(advance, 930)
  }, 220)
}
const observer = new IntersectionObserver(entries => {
  if (entries[0].isIntersecting) {
    observer.disconnect()
    play(current)
  }
}, {threshold:.5})
observer.observe(screenEl)
buttons.forEach(button => button.addEventListener('click', () => play(button.dataset.scene)))
document.querySelector('#replay').addEventListener('click', () => play(current))
document.querySelector('.watch').addEventListener('click', () => {
  observer.disconnect()
  play(current)
})

const copy = document.querySelector('#copy')
let restore
copy.addEventListener('click', async () => {
  const code = document.querySelector('#commands')
  try {
    await navigator.clipboard.writeText(code.textContent)
    copy.textContent = 'Copied'
  } catch {
    const range = document.createRange()
    range.selectNodeContents(code)
    const selection = getSelection()
    selection.removeAllRanges()
    selection.addRange(range)
    copy.textContent = 'Select and copy'
  }
  clearTimeout(restore)
  restore = setTimeout(() => { copy.textContent = 'Copy commands' }, 2300)
})
