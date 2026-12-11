importScripts('vendor/kuromoji/kuromoji.js')

const dictionary = 'vendor/kuromoji/dict/'
const tokenizer = new Promise((resolve, reject) => {
  self.kuromoji.builder({ dicPath: dictionary }).build((error, instance) => {
    if (error) reject(error)
    else resolve(instance)
  })
})

const kanji = /[㐀-鿿々〆豈-﫿\u{20000}-\u{323af}]/u
const toHiragana = text => text.replace(/[ァ-ヶ]/g, char =>
  String.fromCharCode(char.charCodeAt(0) - 0x60))

function furigana(text, instance) {
  const results = []
  let cursor = 0
  for (const token of instance.tokenize(text)) {
    const word = token.surface_form
    const index = text.indexOf(word, cursor)
    if (index < 0) continue
    cursor = index + word.length
    if (!token.reading || !kanji.test(word)) continue

    const spelling = toHiragana(word)
    const reading = toHiragana(token.reading)
    if (!/^[ぁ-ゖー]+$/.test(reading)) continue
    let left = 0
    let right = 0
    while (left < spelling.length && spelling[left] === reading[left]) left++
    while (right < spelling.length - left && right < reading.length - left
      && spelling[spelling.length - right - 1] === reading[reading.length - right - 1]) right++
    if (reading.length > left + right) {
      results.push({
        start: index + left,
        end: cursor - right,
        reading: reading.slice(left, reading.length - right),
      })
    }
  }
  return results
}

self.onmessage = async ({ data: { id, texts } }) => {
  try {
    const instance = await tokenizer
    self.postMessage({ id, readings: texts.map(text => furigana(text, instance)) })
  } catch (error) {
    self.postMessage({ id, error: error.message })
  }
}
