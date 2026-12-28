const mongoose = require('mongoose');
const moderation = require('../services/moderationService');
const notificationService = require('../services/notificationService');

const USER_NOT_FOUND = { error: "This account doesn't exist any more." };
const BAD_REPORT = { error: 'Open the report again and retry.' };
const LISTING_NOT_FOUND = { error: "This listing doesn't exist any more." };

// The report an action was taken from, if any: undefined when none was sent, null when it isn't an ID.
function reportIdOf(body) {
  const { report } = body ?? {};
  if (report === undefined || report === null || report === '') return undefined;
  return typeof report === 'string' && mongoose.isValidObjectId(report) ? report : null;
}

function failure(res, result, notFound) {
  if (result.status === 404) return res.status(404).json(notFound);
  const { status, notice: _notice, ...body } = result;
  return res.status(status).json(body);
}

async function listUsers(req, res) {
  const query = moderation.readListQuery(req.query, { role: moderation.USER_ROLES, status: moderation.USER_STATUS_FILTERS });
  if (query.error) return res.status(400).json({ error: query.error });
  return res.json(await moderation.listUsers(query));
}

async function exportUsers(req, res) {
  const query = moderation.readListQuery(req.query, { role: moderation.USER_ROLES, status: moderation.USER_STATUS_FILTERS });
  if (query.error) return res.status(400).json({ error: query.error });
  return res.json(await moderation.exportUsers(query));
}

async function userDetails(req, res) {
  const found = await moderation.userDetails(req.params.id);
  if (!found) return res.status(404).json(USER_NOT_FOUND);
  return res.json(found);
}

function userDecision(apply) {
  return async (req, res) => {
    const { reason, note, whenOrdersEnd } = req.body ?? {};
    const reportId = reportIdOf(req.body);
    if (reportId === null) return res.status(400).json(BAD_REPORT);
    const result = await apply({
      id: req.params.id, admin: req.user, reasonCode: reason, note, whenOrdersEnd: whenOrdersEnd === true, reportId,
    });
    if (result.status !== 200) return failure(res, result, USER_NOT_FOUND);
    return res.json(await moderation.userDetails(req.params.id));
  };
}

async function listListings(req, res) {
  const query = moderation.readListQuery(req.query, { status: moderation.LISTING_FILTERS });
  if (query.error) return res.status(400).json({ error: query.error });
  const { stall } = req.query;
  if (stall !== undefined && stall !== '') {
    if (!mongoose.isValidObjectId(stall)) return res.status(400).json({ error: 'Choose a stall from the list.' });
    query.stall = stall;
  }
  return res.json(await moderation.listListings(query));
}

async function listingDetails(req, res) {
  const found = await moderation.listingDetails(req.params.id);
  if (!found) return res.status(404).json(LISTING_NOT_FOUND);
  return res.json(found);
}

function listingDecision(apply) {
  return async (req, res) => {
    const { reason, note, cancelOrders } = req.body ?? {};
    const reportId = reportIdOf(req.body);
    if (reportId === null) return res.status(400).json(BAD_REPORT);
    const result = await apply({
      id: req.params.id, admin: req.user, reasonCode: reason, note, cancelOrders: cancelOrders === true, reportId,
    });
    if (result.status !== 200) return failure(res, result, LISTING_NOT_FOUND);
    if (result.notice) notificationService.inBackground(() => notificationService.deliver([result.notice]));
    return res.json({ ...(await moderation.listingDetails(req.params.id)), cancelledOrders: result.cancelledOrders ?? 0 });
  };
}

module.exports = {
  listUsers,
  exportUsers,
  userDetails,
  suspendUser: userDecision(moderation.suspendUser),
  unsuspendUser: userDecision(moderation.unsuspendUser),
  listListings,
  listingDetails,
  removeListing: listingDecision(moderation.removeListing),
  restoreListing: listingDecision(moderation.restoreListing),
  USER_NOT_FOUND,
  LISTING_NOT_FOUND,
};
