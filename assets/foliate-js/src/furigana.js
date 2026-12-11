const kanji = /[㐀-鿿々〆豈-﫿\u{20000}-\u{323af}]/u
const kana = /[ぁ-ゖァ-ヺ]/
const isJapanese = code => /^ja(?:-|$)/i.test(code ?? '')
const excluded = 'ruby, rt, rp, script, style, pre, code, textarea, svg, math'
const generated = 'ruby[data-ls-furigana]'

export const isInlineFurigana = element =>
  Boolean(element?.matches?.('span.furigana') &&
    /^(?:〔[ぁ-ゖー]+〕|《[ぁ-ゖー]+》)$/.test(element.textContent.trim()))

export function textWithoutReadings(root, excludeTranslations = true) {
  const pieces = []
  const visit = node => {
    if (node.nodeType === 3) {
      pieces.push(node.nodeValue)
      return
    }
    if (node.matches?.('rt, rp') || isInlineFurigana(node) ||
      (excludeTranslations && node.matches?.('.translated-text'))) return
    if (node.localName === 'br') pieces.push('\n')
    else for (const child of node.childNodes) visit(child)
  }
  visit(root)
  return pieces.join('')
}

let sequence = 0
let worker
const callbacks = new Map()

function requestReadings(texts) {
  if (!worker) {
    worker = new Worker(new URL('src/furigana_worker.js', document.baseURI))
    worker.onmessage = ({ data }) => {
      const pending = callbacks.get(data.id)
      callbacks.delete(data.id)
      if (data.error) pending?.reject(new Error(data.error))
      else pending?.resolve(data.readings)
    }
    worker.onerror = error => {
      for (const pending of callbacks.values()) pending.reject(error)
      callbacks.clear()
      worker?.terminate()
      worker = null
    }
  }
  const id = sequence++
  return new Promise((resolve, reject) => {
    callbacks.set(id, { resolve, reject })
    worker.postMessage({ id, texts })
  })
}

export class Furigana {
  #enabled = false
  #revision = 0
  #documents = new Set()
  #active = new WeakSet()

  observeDocument(doc) {
    for (const previous of this.#documents) {
      if (!previous.defaultView) this.#documents.delete(previous)
    }
    this.#documents.add(doc)
    if (this.#enabled) this.#annotateDocument(doc)
  }

  setEnabled(enabled) {
    if (enabled === this.#enabled) return
    this.#enabled = enabled
    this.#revision++
    this.#active = new WeakSet()
    for (const doc of this.#documents) {
      if (enabled) {
        this.#annotateDocument(doc)
        for (const wrapper of doc.querySelectorAll('.translated-text')) {
          this.annotateTranslations(wrapper)
        }
      } else {
        for (const ruby of doc.querySelectorAll(generated)) {
          const parent = ruby.parentNode
          ruby.replaceWith(ruby.firstChild)
          parent.normalize()
        }
      }
    }
  }

  annotateTranslations(wrapper) {
    if (!this.#enabled) return
    for (const line of wrapper.children) {
      if (isJapanese(line.getAttribute('lang'))) this.#annotate(line, true)
    }
  }

  #annotateDocument(doc) {
    const root = doc.body
    if (!root) return
    const tag = doc.documentElement.getAttribute('lang')
      || doc.documentElement.getAttribute('xml:lang')
    if (isJapanese(tag) || kana.test(root.textContent.slice(0, 12000))) {
      this.#annotate(root, false)
    }
  }

  async #annotate(root, translated) {
    const active = this.#active
    if (active.has(root)) return
    active.add(root)
    const revision = this.#revision
    const doc = root.ownerDocument
    const walker = doc.createTreeWalker(root, NodeFilter.SHOW_TEXT)
    const nodes = []
    while (walker.nextNode()) {
      const node = walker.currentNode
      const parent = node.parentElement
      if (!parent || !kanji.test(node.nodeValue) || parent.closest(excluded)) continue
      if (isInlineFurigana(node.nextSibling)) continue
      if (!translated && parent.closest('.translated-text')) continue
      const language = parent.closest('[lang]')
      if (language && language !== doc.documentElement
        && !isJapanese(language.getAttribute('lang'))) continue
      nodes.push(node)
    }

    try {
      for (let start = 0; start < nodes.length && revision === this.#revision; start += 24) {
        const batch = nodes.slice(start, start + 24)
        const texts = batch.map(node => node.nodeValue)
        const readings = await requestReadings(texts)
        if (revision !== this.#revision) break
        batch.forEach((node, index) => {
          if (!node.isConnected || node.nodeValue !== texts[index] || !readings[index]?.length) return
          const fragment = doc.createDocumentFragment()
          let cursor = 0
          for (const { start, end, reading } of readings[index]) {
            fragment.append(doc.createTextNode(texts[index].slice(cursor, start)))
            const ruby = doc.createElement('ruby')
            ruby.setAttribute('data-ls-furigana', '')
            const rt = doc.createElement('rt')
            rt.setAttribute('aria-hidden', 'true')
            rt.style.userSelect = 'none'
            rt.textContent = reading
            ruby.append(doc.createTextNode(texts[index].slice(start, end)), rt)
            fragment.append(ruby)
            cursor = end
          }
          fragment.append(doc.createTextNode(texts[index].slice(cursor)))
          node.replaceWith(fragment)
        })
      }
    } catch (error) {
      console.warn('Could not load Japanese readings:', error)
    } finally {
      active.delete(root)
    }
  }

  destroy() {
    this.setEnabled(false)
    this.#documents.clear()
  }
}
