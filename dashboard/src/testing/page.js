import './fakeDom'
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { API_URL } from '../core/api/client'

// Every request the page makes waits here until the test answers it, so replies can come in any order.
export function fakeServer() {
  const waiting = []
  globalThis.fetch = (url, { method, headers, body }) => new Promise((resolve) => {
    waiting.push({ path: url.replace(API_URL, ''), method, token: headers.Authorization, body: body && JSON.parse(body), resolve })
  })
  return {
    waiting: (path) => waiting.filter((request) => request.path.startsWith(path)),
    async answer(path, data, status = 200, method = 'GET') {
      const index = waiting.findIndex((request) => request.path === path && request.method === method)
      if (index === -1) throw new Error(`Nothing asked for ${method} ${path}. Waiting: ${waiting.map((request) => `${request.method} ${request.path}`).join(', ')}`)
      const [request] = waiting.splice(index, 1)
      await act(async () => request.resolve({ ok: status < 400, status, json: async () => data }))
      return request
    },
  }
}

export async function draw(element) {
  const root = createRoot(document.body.appendChild(document.createElement('div')))
  await act(async () => root.render(element))
  return {
    redraw: (next) => act(async () => root.render(next)),
    remove: () => act(async () => root.unmount()),
  }
}

export const pageText = () => document.body.textContent

export function all(match, node = document.body) {
  return node.childNodes.flatMap((child) => [...(match(child) ? [child] : []), ...all(match, child)])
}

const nameOf = (node) => node.getAttribute('aria-label') ?? node.textContent

export function button(name) {
  const found = all((node) => node.nodeName === 'BUTTON' && nameOf(node) === name).at(-1)
  if (!found) throw new Error(`No button "${name}" on the page: ${pageText()}`)
  return found
}

// React reads `disabled` from the button it draws.
export const isOff = (name) => button(name).hasAttribute('disabled')

async function send(type, target) {
  const path = []
  for (let node = target; node; node = node.parentNode) path.push(node)
  const event = { type, target, button: 0, bubbles: true, timeStamp: 0, defaultPrevented: false, preventDefault() { this.defaultPrevented = true }, stopPropagation() {} }
  const run = (nodes, capture) => nodes.forEach((node) => node.listeners
    .filter((listener) => listener.type === type && listener.capture === capture)
    .forEach((listener) => listener.handler.call(node, event)))
  await act(async () => {
    run([...path].reverse(), true)
    run(path, false)
  })
}

export const click = (name) => send('click', button(name))
export const choose = (value) => send('click', all((node) => node.nodeName === 'INPUT' && node.value === value).at(-1))
export const submit = () => send('submit', all((node) => node.nodeName === 'FORM').at(-1))
