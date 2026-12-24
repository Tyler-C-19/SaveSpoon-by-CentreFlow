// Malaysia keeps UTC+8 all year, so its days can be counted without a time zone database.
const DAY_MS = 24 * 60 * 60 * 1000;
const OFFSET_MS = 8 * 60 * 60 * 1000;

const dayOf = (date) => Math.floor((new Date(date).getTime() + OFFSET_MS) / DAY_MS);

const dayStart = (day) => new Date(day * DAY_MS - OFFSET_MS);

// Monday 1 to Sunday 7. Day 0, 1 January 1970, was a Thursday.
const weekdayOf = (day) => ((day + 3) % 7) + 1;

module.exports = { DAY_MS, dayOf, dayStart, weekdayOf };
