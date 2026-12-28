const reviews = require('../services/reportReviewService');
const moderation = require('../services/moderationService');
const notificationService = require('../services/notificationService');

const NOT_FOUND = { error: "This report doesn't exist any more." };

async function list(req, res) {
  const query = moderation.readListQuery(req.query, { status: reviews.STATUS_FILTERS, type: reviews.TYPE_FILTERS });
  if (query.error) return res.status(400).json({ error: query.error });
  return res.json(await reviews.listReports(query));
}

async function exportList(req, res) {
  const query = moderation.readListQuery(req.query, { status: reviews.STATUS_FILTERS, type: reviews.TYPE_FILTERS });
  if (query.error) return res.status(400).json({ error: query.error });
  return res.json(await reviews.exportReports(query));
}

async function details(req, res) {
  const found = await reviews.reportDetails(req.params.id);
  if (!found) return res.status(404).json(NOT_FOUND);
  return res.json(found);
}

function decision(status) {
  return async (req, res) => {
    const { outcome, note, closeOthers, action } = req.body ?? {};
    const result = await reviews.closeReport({
      id: req.params.id, admin: req.user, status, outcome, note, closeOthers: closeOthers === true,
      action: action && typeof action === 'object' ? action : undefined,
    });
    if (result.status === 404) return res.status(404).json(NOT_FOUND);
    if (result.status !== 200) return res.status(result.status).json({ error: result.error });
    if (result.notices.length) notificationService.inBackground(() => notificationService.deliver(result.notices));
    return res.json({ ...(await reviews.reportDetails(req.params.id)), closed: result.closed, done: result.done });
  };
}

module.exports = {
  list,
  exportList,
  details,
  resolve: decision('resolved'),
  dismiss: decision('dismissed'),
  NOT_FOUND,
};
