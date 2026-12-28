// The dark pill under the chosen option slides only when another option is picked. When the bar
// itself changes size (window resized, labels re-measured) the pill follows at once, so it never
// stretches across the bar on its way.
export function holdStill(group) {
  group.dataset.still = ''
  cancelAnimationFrame(group.stillFrame)
  group.stillFrame = requestAnimationFrame(() => {
    group.stillFrame = requestAnimationFrame(() => delete group.dataset.still)
  })
}

// A ResizeObserver reports every element once when it starts watching; only later reports are
// real size changes.
export function afterFirstReport(callback) {
  let started = false
  return () => {
    if (started) callback()
    started = true
  }
}
