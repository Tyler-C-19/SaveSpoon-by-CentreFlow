// The small part of a browser page that React needs to draw components in tests.
class FakeNode {
  constructor(nodeType, nodeName, ownerDocument) {
    this.nodeType = nodeType
    this.nodeName = nodeName
    this.ownerDocument = ownerDocument
    this.parentNode = null
    this.childNodes = []
    this.listeners = []
  }

  get firstChild() { return this.childNodes[0] ?? null }
  get lastChild() { return this.childNodes.at(-1) ?? null }
  get parentElement() { return this.parentNode?.nodeType === 1 ? this.parentNode : null }
  get nextSibling() {
    const siblings = this.parentNode?.childNodes ?? []
    return siblings[siblings.indexOf(this) + 1] ?? null
  }

  get textContent() { return this.nodeType === 3 ? this.nodeValue : this.childNodes.map((child) => child.textContent).join('') }
  set textContent(text) {
    this.childNodes.forEach((child) => { child.parentNode = null })
    this.childNodes = []
    if (text !== '') this.appendChild(this.ownerDocument.createTextNode(text))
  }

  appendChild(child) { return this.insertBefore(child, null) }

  insertBefore(child, next) {
    child.parentNode?.removeChild(child)
    this.childNodes.splice(next ? this.childNodes.indexOf(next) : this.childNodes.length, 0, child)
    child.parentNode = this
    return child
  }

  removeChild(child) {
    this.childNodes.splice(this.childNodes.indexOf(child), 1)
    child.parentNode = null
    return child
  }

  contains(node) {
    for (let at = node; at; at = at.parentNode) if (at === this) return true
    return false
  }

  addEventListener(type, handler, options) {
    this.listeners.push({ type, handler, capture: options === true || Boolean(options?.capture) })
  }

  removeEventListener(type, handler) {
    this.listeners = this.listeners.filter((listener) => listener.type !== type || listener.handler !== handler)
  }
}

class FakeElement extends FakeNode {
  constructor(tag, ownerDocument, namespaceURI) {
    super(1, namespaceURI.endsWith('xhtml') ? tag.toUpperCase() : tag, ownerDocument)
    this.tagName = this.nodeName
    this.namespaceURI = namespaceURI
    this.attributes = new Map()
    this.dataset = {}
    this.style = { setProperty() {} }
  }

  setAttribute(name, value) { this.attributes.set(name, String(value)) }
  removeAttribute(name) { this.attributes.delete(name) }
  getAttribute(name) { return this.attributes.get(name) ?? null }
  hasAttribute(name) { return this.attributes.has(name) }
  focus() {}
  getBoundingClientRect() { return { left: 0, top: 0, width: 0, height: 0 } }
  getAnimations() { return [] }
  querySelector() { return null }
  querySelectorAll() { return [] }

  animate() {
    const animation = { onfinish: null, cancel() {} }
    queueMicrotask(() => animation.onfinish?.())
    return animation
  }
}

const HTML = 'http://www.w3.org/1999/xhtml'
const document = new FakeNode(9, '#document', null)
Object.assign(document, {
  visibilityState: 'visible',
  createElement: (tag) => new FakeElement(tag, document, HTML),
  createElementNS: (namespace, tag) => new FakeElement(tag, document, namespace),
  createTextNode: (text) => Object.assign(new FakeNode(3, '#text', document), { nodeValue: String(text) }),
  querySelectorAll: () => [],
})
document.documentElement = document.appendChild(document.createElement('html'))
document.body = document.documentElement.appendChild(document.createElement('body'))
document.activeElement = document.body

const window = {
  document,
  location: { origin: 'http://localhost', href: 'http://localhost/', protocol: 'http:', host: 'localhost' },
  navigator: globalThis.navigator,
  HTMLIFrameElement: class {},
  addEventListener() {},
  removeEventListener() {},
  getSelection: () => null,
  matchMedia: (query) => ({ matches: query.includes('reduce'), addEventListener() {}, removeEventListener() {} }),
}
document.defaultView = window

Object.assign(globalThis, {
  window,
  document,
  HTMLIFrameElement: window.HTMLIFrameElement,
  Element: FakeElement,
  getComputedStyle: () => ({ opacity: '1' }),
  requestAnimationFrame: (run) => setTimeout(run, 0),
  cancelAnimationFrame: (timer) => clearTimeout(timer),
  IS_REACT_ACT_ENVIRONMENT: true,
})
