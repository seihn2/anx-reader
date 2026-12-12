import { Furigana, textWithoutReadings } from './furigana.js'

// Translation modes
export const TranslationMode = {
  OFF: 'off',
  TRANSLATION_ONLY: 'translation-only', 
  ORIGINAL_ONLY: 'original-only',
  BILINGUAL: 'bilingual'
}

// Make TranslationMode globally available for debugging
if (typeof window !== 'undefined') {
  window.TranslationMode = TranslationMode
}

// Translation function that calls Flutter's translation service
const translate = (text, sourceLanguage, previous) =>
  window.flutter_inappwebview.callHandler('translateParagraph', text, sourceLanguage, previous)

// A quick swipe should not start a paid request. Speculation is always relative
// to the last visible source element, never to the last completed translation.
const dwell = 260
const lookAheadDelay = 1100


export class Translator {
  #translationMode = TranslationMode.OFF
  observedElements = new Set()
  #translatedElements = new WeakMap()
  #observer = null
  #settings = null
  #revision = 0
  #visible = new Set()
  #neighbours = new WeakMap()
  #failed = new WeakSet()
  #cache = new Map()
  #timer
  #changedAt = 0
  #busy = false
  #lookAhead = 1000
  #window = 1200
  #furigana = new Furigana()

  constructor() {
    this.#initializeObserver()
    document.addEventListener('visibilitychange', this.#changed)
  }

  #initializeObserver() {
    // The implicit root clips through the iframe and the paginator on both
    // axes. A paragraph in a different column is not on the current page.
    this.#observer = new IntersectionObserver(entries => {
      for (const { target, isIntersecting, intersectionRect } of entries) {
        if (isIntersecting && intersectionRect.width > 0 && intersectionRect.height > 0) {
          this.#visible.add(target)
        } else {
          this.#visible.delete(target)
          this.#failed.delete(target)
        }
      }
      this.#changed()
    }, { rootMargin: '0px', threshold: [0, 0.001] })
  }

  #changed = () => {
    this.#changedAt = Date.now()
    this.#schedule()
  }

  #active() {
    return !document.hidden && (this.#translationMode === TranslationMode.BILINGUAL ||
      this.#translationMode === TranslationMode.TRANSLATION_ONLY)
  }

  #schedule() {
    clearTimeout(this.#timer)
    if (this.#busy || !this.#active() || !this.#visible.size) return
    this.#timer = setTimeout(() => this.#pump(),
      Math.max(0, this.#changedAt + dwell - Date.now()))
  }

  #eligible(element) {
    return element?.isConnected && element.ownerDocument.defaultView &&
      !this.#translatedElements.has(element) && !this.#failed.has(element)
  }

  async #pump() {
    if (!this.#active() || this.#busy) return
    // Re-evaluate after every response. Added lines can push later paragraphs
    // off screen, so taking a snapshot and Promise.all-ing it wastes requests.
    const visible = [...this.#visible].filter(el =>
      el.isConnected && el.ownerDocument.defaultView)
    visible.sort((a, b) =>
      this.#neighbours.get(a).index - this.#neighbours.get(b).index)
    let target = visible.find(el => this.#eligible(el))
    if (!target && visible.length && this.#lookAhead) {
      let next = this.#neighbours.get(visible[visible.length - 1])?.next
      const wait = this.#changedAt + lookAheadDelay - Date.now()
      if (wait > 0) {
        this.#timer = setTimeout(() => this.#pump(), wait)
        return
      }
      // Count already completed paragraphs against this same fixed window.
      let remaining = this.#lookAhead
      for (let n = 0; next && n < 12; n++) {
        remaining -= Array.from(this.#source(next)).length
        if (remaining < 0 || this.#visible.has(next) || !next.getClientRects().length) break
        if (this.#eligible(next)) {
          target = next
          break
        }
        next = this.#neighbours.get(next)?.next
      }
    }
    if (!target) return
    this.#busy = true
    try {
      await this.#translateElement(target)
    } finally {
      this.#busy = false
      // Let the browser recompute the intersection after laying out the result.
      this.#changedAt = Math.max(this.#changedAt, Date.now() - dwell + 70)
      this.#schedule()
    }
  }

  #source(element) {
    return this.#translatedElements.get(element)?.originalText ??
      textWithoutReadings(element).trim()
  }

  #context(element) {
    if (!this.#window) return ''
    const read = (dir, limit) => {
      const parts = []
      let node = this.#neighbours.get(element)?.[dir]
      for (let n = 0; node && limit > 0 && n < 96; n++) {
        const text = Array.from(this.#source(node))
        if (dir === 'previous') parts.unshift(text.slice(-limit).join(''))
        else parts.push(text.slice(0, limit).join(''))
        limit -= text.length + 1
        node = this.#neighbours.get(node)?.[dir]
      }
      return parts.join('\n')
    }
    const after = Math.floor(this.#window / 4)
    const previous = read('previous', this.#window - after)
    const following = read('next', this.#window - Array.from(previous).length)
    return previous || following ? JSON.stringify({ previous, following }) : ''
  }

  async setTranslationMode(mode, settings = this.#settings, lookAhead = this.#lookAhead, windowSize = this.#window) {
    if (!Object.values(TranslationMode).includes(mode)) return
    const oldMode = this.#translationMode
    this.#translationMode = mode
    this.#lookAhead = lookAhead === true ? 600 : Math.min(Number(lookAhead), 6000)
    this.#window = Math.min(windowSize, 6000)
    if (settings !== this.#settings) {
      this.#settings = settings
      this.#resetTranslatedElements()
    }
    if (oldMode !== mode) {
      this.#failed = new WeakSet()
      this.#updateTranslationDisplay()
    }
    this.#changed()

    // Re-render annotations after translation mode change (and after translation completion)
    if (window.reader && window.reader.annotationsByValue) {
      const existingAnnotations = Array.from(window.reader.annotationsByValue.values())
      if (existingAnnotations.length > 0) {
        // console.log('Re-rendering annotations after translation mode change:', existingAnnotations.length)
        window.renderAnnotations(existingAnnotations)
      }
    }
  }

  getTranslationMode() {
    return this.#translationMode
  }

  setFurigana(enabled) {
    this.#furigana.setEnabled(enabled)
  }

  observeDocument(doc) {
    // console.log('Observing document for translation, doc:', doc)
    if (!doc) {
      console.warn('No document provided to observeDocument')
      return
    }
    // Drop detached chapters so their DOM cannot accumulate over a long book.
    for (const element of this.observedElements) {
      if (!element.isConnected || !element.ownerDocument.defaultView) {
        this.#observer.unobserve(element)
        this.observedElements.delete(element)
        this.#visible.delete(element)
      }
    }
    this.#furigana.observeDocument(doc)
        
    const textElements = this.#walkTextNodes(doc.body || doc.documentElement)
    // console.log(`Found ${textElements.length} text elements to observe`)
    
    textElements.forEach((element, index) => {
      this.#neighbours.set(element, {
        index, previous: textElements[index - 1], next: textElements[index + 1]
      })
      if (!this.observedElements.has(element)) {
        this.#observer.observe(element)
        this.observedElements.add(element)
        // console.log('Added element to observer:', element.tagName, element.textContent?.substring(0, 50))
      }
    })
    
    // console.log(`Total observed elements: ${this.observedElements.size}`)
  }

  #resetTranslatedElements() {
    this.observedElements.forEach(element => {
      const translationElements = element.querySelectorAll('.translated-text')
      translationElements.forEach(trans => trans.remove())
      
      // Restore original text if hidden
      this.#restoreOriginalText(element)
    })
    this.#translatedElements = new WeakMap()
    this.#failed = new WeakSet()
    this.#cache.clear()
    clearTimeout(this.#timer)
    this.#revision++
  }

  clearTranslations() {
    this.#resetTranslatedElements()
    
    // Clear observer
    this.#observer.disconnect()
    this.observedElements.clear()
    this.#visible.clear()
    
    // Reinitialize observer
    this.#initializeObserver()
  }

  #walkTextNodes(root, rejectTags = ['pre', 'code', 'math', 'style', 'script']) {
    const elements = []
    
    const walk = (node, depth = 0) => {
      if (depth > 15) return
      
      const children = Array.from(node.children || [])
      for (const child of children) {
        if (rejectTags.includes(child.tagName.toLowerCase())) {
          continue
        }
        
        // Skip translation elements
        if (child.classList.contains('translated-text') || child.hidden || child.matches('rt, rp')) {
          continue
        }
        
        // Never send a whole chapter because its container also has a label.
        if (Array.from(child.children).some(el =>
          el.matches('p, section, article, li, ul, ol, blockquote, h1, h2, h3, h4, h5, h6, div'))) {
          walk(child, depth + 1)
          continue
        }

        const hasDirectText = Array.from(child.childNodes).some(node => {
          if (node.nodeType === Node.TEXT_NODE && node.textContent?.trim()) {
            return true
          }
          if (node.nodeType === Node.ELEMENT_NODE && node.tagName === 'SPAN') {
            return true
          }
          return false
        })
        
        if (child.children.length === 0 && child.textContent?.trim()) {
          elements.push(child)
        } else if (hasDirectText) {
          elements.push(child)
        } else if (child.children.length > 0) {
          walk(child, depth + 1)
        }
      }
    }
    
    walk(root)
    return elements
  }

  async #translateElement(element) {
    const revision = this.#revision
    try {
      const text = this.#source(element)
      if (!text) return
      const source = element.closest('[lang], [xml\\:lang]')
      const language = source?.getAttribute('lang') || source?.getAttribute('xml:lang') || ''
      const context = this.#context(element)
      const key = JSON.stringify([language, context, text])
      const translations = this.#cache.get(key) || await translate(text, language, context)
      if (revision !== this.#revision) return
      if (!Array.isArray(translations) || !translations.some(t => t?.text?.trim())) return
      this.#cache.set(key, translations)
      if (this.#cache.size > 120) this.#cache.delete(this.#cache.keys().next().value)
      if (!element.isConnected || !element.ownerDocument.defaultView) return
      this.#translatedElements.set(element, { originalText: text, translations })
      this.#applyTranslation(element, translations)
    } catch (error) {
      console.warn('Translation failed:', error)
    } finally {
      // An empty response or a missing API key must not create a retry loop.
      if (revision === this.#revision && !this.#translatedElements.has(element))
        this.#failed.add(element)
    }
  }

  #applyTranslation(element, translations) {
    // Remove existing translation if any
    const existingTranslation = element.querySelector('.translated-text')
    if (existingTranslation) {
      existingTranslation.remove()
    }
    
    // Create translation wrapper
    const wrapper = document.createElement('span')
    wrapper.className = 'translated-text'
    wrapper.setAttribute('data-translation-mark', '1')
    wrapper.style.display = 'block'
    // wrapper.style.fontSize = '0.9em'
    // wrapper.style.color = '#666'
    // wrapper.style.fontStyle = 'italic'
    wrapper.style.marginTop = '0.2em'
    for (const { language, text } of translations) {
      if (typeof text !== 'string' || !text.trim()) continue
      const line = element.ownerDocument.createElement('span')
      line.lang = language
      line.style.display = 'block'
      line.style.marginBlockStart = '0.25em'
      line.textContent = text
      wrapper.append(line)
    }
    if (!wrapper.childElementCount) return
    
    // Apply based on current mode
    this.#updateElementDisplay(element, wrapper)
    
    element.appendChild(wrapper)
    this.#furigana.annotateTranslations(wrapper)
  }

  #updateElementDisplay(element, translationWrapper) {
    const data = this.#translatedElements.get(element)
    if (!data) return
    
    switch (this.#translationMode) {
      case TranslationMode.TRANSLATION_ONLY:
        this.#hideOriginalText(element)
        translationWrapper.style.display = 'block'
        break
        
      case TranslationMode.ORIGINAL_ONLY:
        this.#restoreOriginalText(element)
        translationWrapper.style.display = 'none'
        break
        
      case TranslationMode.BILINGUAL:
        this.#restoreOriginalText(element)
        translationWrapper.style.display = 'block'
        break
        
      case TranslationMode.OFF:
      default:
        this.#restoreOriginalText(element)
        translationWrapper.style.display = 'none'
        break
    }
  }

  #hideOriginalText(element) {
    // Use CSS to hide original content instead of removing DOM nodes
    if (!element.hasAttribute('data-original-visibility')) {
      element.setAttribute('data-original-visibility', 'hidden')
      
      // Hide all child nodes except translation elements using CSS
      Array.from(element.childNodes).forEach(node => {
        if (node.nodeType === Node.ELEMENT_NODE) {
          const el = node
          if (!el.classList || !el.classList.contains('translated-text')) {
            // Store and hide using CSS
            if (!el.hasAttribute('data-original-display')) {
              el.setAttribute('data-original-display', el.style.display || 'initial')
              el.style.display = 'none'
            }
          }
        } else if (node.nodeType === Node.TEXT_NODE) {
          // For text nodes, store content and make invisible
          if (!node.__originalContent) {
            node.__originalContent = node.textContent
            node.textContent = ''
          }
        }
      })
    }
    
    // Mark element as having hidden text
    element.classList.add('translation-source-hidden')
  }

  #restoreOriginalText(element) {
    // Restore visibility by reversing the hide operations
    if (element.hasAttribute('data-original-visibility')) {
      // Restore all child nodes
      Array.from(element.childNodes).forEach(node => {
        if (node.nodeType === Node.ELEMENT_NODE) {
          const el = node
          if (!el.classList || !el.classList.contains('translated-text')) {
            // Restore original display
            if (el.hasAttribute('data-original-display')) {
              const originalDisplay = el.getAttribute('data-original-display')
              el.style.display = originalDisplay === 'initial' ? '' : originalDisplay
              el.removeAttribute('data-original-display')
            }
          }
        } else if (node.nodeType === Node.TEXT_NODE) {
          // Restore text content
          if (node.__originalContent !== undefined) {
            node.textContent = node.__originalContent
            delete node.__originalContent
          }
        }
      })
      
      element.removeAttribute('data-original-visibility')
    }
    
    element.classList.remove('translation-source-hidden')
  }

  #updateTranslationDisplay() {
    // console.log('Updating translation display for mode:', this.#translationMode, 'Elements:', this.observedElements.size)
    this.observedElements.forEach(element => {
      const translationWrapper = element.querySelector('.translated-text')
      if (translationWrapper) {
        // console.log('Updating display for element with translation:', element)
        this.#updateElementDisplay(element, translationWrapper)
      } else {
        // console.log('No translation wrapper found for element:', element)
      }
    })
  }

  destroy() {
    document.removeEventListener('visibilitychange', this.#changed)
    this.clearTranslations()
    this.#furigana.destroy()
    this.#observer = null
  }
}
