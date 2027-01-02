import { afterEach, expect, test } from 'vitest'
import { click, draw, pageText } from '../../testing/page'
import NotificationBell from './NotificationBell'
import { NOTHING_TO_REVIEW } from './tasks'
import { TasksContext } from './tasksContext'

let page
afterEach(() => page.remove())

const bell = (state) => <TasksContext.Provider value={{ tasks: null, error: '', refresh: () => {}, ...state }}><NotificationBell /></TasksContext.Provider>

test('the bell says nothing to review only once the tasks are known', async () => {
  page = await draw(bell())
  await click('Notifications')
  expect(pageText()).toContain('Checking for tasks…')
  expect(pageText()).not.toContain(NOTHING_TO_REVIEW)

  await page.redraw(bell({ error: 'Something went wrong.' }))
  expect(pageText()).toContain("Couldn't check for tasks: Something went wrong.")
  expect(pageText()).not.toContain(NOTHING_TO_REVIEW)

  await page.redraw(bell({ tasks: { total: 0, items: [] } }))
  expect(pageText()).toContain(NOTHING_TO_REVIEW)
  await click('Notifications, nothing to review')
})
