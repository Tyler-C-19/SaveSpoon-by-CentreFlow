const reports = require('../services/reportService');

// POST /api/reports: a customer reports a listing, its photo or its stall; a vendor reports a
// customer from one of their orders.
async function createReport(req, res) {
  const { status, body } = await reports.createReport(req.user, req.body ?? {});
  return res.status(status).json(body);
}

// GET /api/reports/customer/:orderId: the full name of the customer on the vendor's own order.
async function getCustomerName(req, res) {
  const { status, body } = await reports.customerNameFor(req.user, req.params.orderId);
  return res.status(status).json(body);
}

module.exports = { createReport, getCustomerName };
