// The reading position is the start of the visible range. Never use the
// chapter text as a fallback when the renderer cannot locate that boundary.
export async function beforePage(view, count = 4200) {
  const range = view?.lastLocation?.range
  const doc = range?.startContainer?.ownerDocument
  if (!doc?.body?.contains(range.startContainer)) return ''
  const content = view.renderer.getContents().find(c => c.doc === doc)
  if (!content) return ''
  const limit = Math.min(4200, Math.max(1, Math.floor(count)))
  const tail = s => Array.from(s).slice(-limit).join('')
  const clean = fragment => {
    fragment.querySelectorAll('script, style, template, noscript, rt, rp, .translated-text, [hidden], [aria-hidden="true"]').forEach(n => n.remove())
    fragment.querySelectorAll('p, div, br, li, h1, h2, h3, section').forEach(n => n.after('\n'))
    return tail(fragment.textContent.replace(/[ \t]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim())
  }
  const previous = doc.createRange()
  previous.selectNodeContents(doc.body)
  previous.setEnd(range.startContainer, range.startOffset)
  let text = clean(previous.cloneContents())
  const index = content.index
  for (let i = index - 1; i >= 0 && i >= index - 2 && Array.from(text).length < limit; i--) {
    const section = view.book?.sections?.[i]
    if (!section?.createDocument || section.linear === 'no') continue
    try {
      const older = await section.createDocument()
      if (older?.body) text = tail((clean(older.body.cloneNode(true)) + '\n' + text).trim())
    } catch { break }
  }
  return text
}
