import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { click, draw, fakeServer, pageText } from '../../testing/page'
import { MemoryRouter } from 'react-router-dom'
import { AuthContext } from '../../core/auth/authContext'
import { rangeText } from './format'
import OverviewPage from './OverviewPage'

vi.mock('recharts', () => {
  const Nothing = () => null
  return Object.fromEntries(['Area', 'AreaChart', 'Bar', 'BarChart', 'CartesianGrid', 'Cell', 'LabelList', 'Line', 'LineChart', 'Pie', 'PieChart', 'ResponsiveContainer', 'Tooltip', 'XAxis', 'YAxis'].map((name) => [name, Nothing]))
})
vi.mock('./RangeSwitch', () => ({ default: ({ onChange }) => <button type="button" onClick={() => onChange('1m')}>Next Range</button> }))

const AUTH = { token: 'token' }
const PATH = '/api/admin/overview?range='
const overview = (range) => ({
  generatedAt: '2026-12-16T14:15:00Z',
  range,
  users: { customers: 10, vendors: 2, admins: 1, newInRange: 3, series: [] },
  listings: { onSaleNow: 4 },
  orders: { today: 2, inRange: 5, unit: 'day', byStatus: { pending: 1, confirmed: 0, completed: 3, cancelled: 1 }, series: [] },
  impact: { mealsSaved: 6, completedValue: 31.5 },
  previous: null,
  insights: { averageOrderValue: 7.5, itemsPerOrder: 1.2, cancellationRate: 20, busiestPickupHour: 18 },
  topVendors: [],
  cancellations: { total: 0, customerByReason: {}, byVendor: 0 },
})

let server
let page

beforeEach(async () => {
  server = fakeServer()
  page = await draw(<MemoryRouter initialEntries={['/?range=1w']}><AuthContext.Provider value={AUTH}><OverviewPage /></AuthContext.Provider></MemoryRouter>)
  await server.answer(`${PATH}1w`, overview('1w'))
})

afterEach(() => page.remove())

const named = (range) => {
  expect(pageText()).toContain(`Impact · ${rangeText(range).title}`)
  expect(pageText()).toContain(`Showing ${rangeText(range).period} ·`)
}

test('the old figures keep their own period until the new ones arrive', async () => {
  named('1w')
  await click('Next Range')
  named('1w')
  await server.answer(`${PATH}1m`, overview('1m'))
  named('1m')
})

test('the old figures keep their own period when the new ones fail to load', async () => {
  await click('Next Range')
  await server.answer(`${PATH}1m`, { error: 'Something went wrong.' }, 500)
  expect(pageText()).toContain("Couldn't refresh: Something went wrong.")
  named('1w')
})
