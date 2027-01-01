const verificationService = require('../services/verificationService');
const notificationService = require('../services/notificationService');
const reportReviewService = require('../services/reportReviewService');

const NOT_FOUND = { error: "This vendor doesn't exist any more." };
const BAD_STATUS = 'Choose a status of all, waiting, verified or rejected.';

async function list(req, res) {
  const status = req.query.status === undefined || req.query.status === '' ? 'all' : req.query.status;
  if (!verificationService.isFilter(status)) return res.status(400).json({ error: BAD_STATUS });
  return res.json({ status, ...(await verificationService.listVendors(status)) });
}

async function details(req, res) {
  const found = await verificationService.vendorDetails(req.params.id);
  if (!found) return res.status(404).json(NOT_FOUND);
  return res.json(found);
}

function decision(action) {
  return async (req, res) => {
    const { reason, note, detailsVersion } = req.body ?? {};
    const result = await verificationService.decide({ id: req.params.id, action, admin: req.user, reasonCode: reason, note, detailsVersion });
    if (result.status === 404) return res.status(404).json(NOT_FOUND);
    if (result.status !== 200) return res.status(result.status).json({ error: result.error });

    if (result.notice) notificationService.inBackground(() => notificationService.deliver([result.notice]));
    const found = await verificationService.vendorDetails(req.params.id);
    return res.json({ changed: result.changed, ...found });
  };
}

async function version(req, res) {
  res.json({ version: await verificationService.vendorsVersion() });
}

// Admin to-do counts for the bell and the Overview card. Other admin pages add their own items.
async function tasks(req, res) {
  const [vendorsWaiting, reportsOpen] = await Promise.all([verificationService.waitingCount(), reportReviewService.openCount()]);
  res.json({
    total: vendorsWaiting + reportsOpen,
    items: [{ type: 'vendors_waiting', count: vendorsWaiting }, { type: 'reports_open', count: reportsOpen }],
  });
}

module.exports = {
  list,
  details,
  verify: decision('verify'),
  reject: decision('reject'),
  unverify: decision('unverify'),
  tasks,
  version,
  NOT_FOUND,
  BAD_STATUS,
};
