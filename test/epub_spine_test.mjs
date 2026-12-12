// Run with node --test test/epub_spine_test.mjs
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

test('EPUB package spine builds section CFIs without a reading filter', async () => {
    const source = await readFile(new URL('../assets/foliate-js/src/epubcfi.js', import.meta.url))
    const { fromElements } = await import('data:text/javascript;base64,' + source.toString('base64'))
    globalThis.NodeFilter = { FILTER_SKIP: 3 }
    const doc = {}
    const element = parentNode => {
        const node = { nodeType: 1, childNodes: [], ownerDocument: doc, parentNode }
        parentNode?.childNodes.push(node)
        return node
    }
    const root = doc.documentElement = element()
    element(root) // metadata
    element(root) // manifest
    const spine = element(root)
    const items = [element(spine), element(spine)]
    assert.deepEqual(fromElements(items), ['epubcfi(/6/2)', 'epubcfi(/6/4)'])
})
