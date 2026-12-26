// Admin to-do items from GET /api/admin/tasks. Other admin pages add their own types here.
const TASK_TEXT = {
  vendors_waiting: {
    text: (count) => `${count} vendor${count === 1 ? '' : 's'} waiting for verification`,
    to: '/vendors?status=waiting',
  },
  reports_open: {
    text: (count) => `${count} open report${count === 1 ? '' : 's'} to review`,
    to: '/reports',
  },
}

export const NOTHING_TO_REVIEW = 'Nothing to review'

// The items with something to do, in the order the server sends them.
export function taskLines(tasks) {
  return (tasks?.items ?? [])
    .filter((item) => item.count > 0 && TASK_TEXT[item.type])
    .map((item) => ({ type: item.type, count: item.count, text: TASK_TEXT[item.type].text(item.count), to: TASK_TEXT[item.type].to }))
}

// The bell's badge: nothing at 0, and "99+" past 99.
export function badgeText(total) {
  if (!total || total < 1) return ''
  return total > 99 ? '99+' : String(total)
}

export function bellLabel(total) {
  if (!total) return 'Notifications, nothing to review'
  return `Notifications, ${total} to review`
}
