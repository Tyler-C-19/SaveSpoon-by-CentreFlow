const mongoose = require('mongoose');
const User = require('../models/User');
const Vendor = require('../models/Vendor');
const Listing = require('../models/Listing');
const Order = require('../models/Order');
const AdminAction = require('../models/AdminAction');
const {
  accountReasonsFor, MAX_MODERATION_NOTE, SUPPORT_EMAIL, reasonTextOf, moderationReasonError,
} = require('../models/moderationOptions');
const { activeOrderFilter } = require('./accountService');
const emailService = require('./emailService');
const pushService = require('./pushService');
const notificationService = require('./notificationService');

// Suspending accounts, straight away or once their active orders are over.
const SUSPENDED_STATUSES = ['suspended', 'suspension_scheduled'];

function countActiveOrdersOf(user, stall, now = new Date()) {
  const owners = [{ customer: user._id }];
  if (stall) owners.push({ vendor: stall._id });
  return Promise.all(owners.map((owner) => Order.countDocuments(activeOrderFilter(owner, now))))
    .then((counts) => counts.reduce((sum, count) => sum + count, 0));
}

async function lastActivePickup(user, stall, now = new Date()) {
  const owners = [{ customer: user._id }];
  if (stall) owners.push({ vendor: stall._id });
  const latest = await Promise.all(owners.map((owner) => Order.findOne(activeOrderFilter(owner, now))
    .sort({ pickupEnd: -1 })
    .select('pickupEnd')
    .lean()));
  const ends = latest.filter(Boolean).map((order) => new Date(order.pickupEnd).getTime());
  return ends.length ? new Date(Math.max(...ends)) : null;
}

async function deviceTokensOf(userId) {
  const found = await User.findById(userId).select('+deviceTokens').lean();
  return found?.deviceTokens ?? [];
}

// Tells the account's phones to check their session now, so an open app signs out at once.
async function signOutDevicesQuietly(tokens) {
  if (!tokens.length) return;
  try {
    await pushService.sendToTokens(tokens, { silent: true, data: { type: 'account_suspended' } });
  } catch (err) {
    console.error("Could not reach the suspended account's phones:", err.message);
  }
}

function plural(count, word) {
  return `${count} ${word}${count === 1 ? '' : 's'}`;
}

function sendQuietly(task) {
  Promise.resolve().then(task).catch((err) => console.error('Could not send email:', err.message));
}

// The inbox entry and push that tell an account its suspension is waiting for its orders, and why.
function scheduledNotice(user, reason) {
  const meanwhile = user.role === 'vendor'
    ? 'Your listings are hidden for now. Please complete your existing orders as planned.'
    : "You can't place new orders for now. Please collect your existing orders as planned.";
  return {
    user: user._id,
    type: 'account_notice',
    title: 'Your account will be suspended',
    body: `Reason: ${reason.replace(/[.!]+$/, '')}.\n\nSaveSpoon is suspending your account once your current orders are completed. `
      + `${meanwhile}\n\nIf you think this is a mistake, email ${SUPPORT_EMAIL} to appeal.`,
  };
}

function cancelledNotice(user) {
  return {
    user: user._id,
    type: 'account_notice',
    title: 'Your account is no longer being suspended',
    body: user.role === 'vendor'
      ? 'Your listings are back on SaveSpoon, and you can add new ones again.'
      : 'You can place orders on SaveSpoon again.',
  };
}

function tellQuietly(notice) {
  notificationService.inBackground(() => notificationService.deliver([notice]));
}

// Suspends the account now: it is signed out everywhere, its stall's listings are hidden and it is emailed.
async function suspendNow({ user, stall, reasonCode, reason, adminId, adminName, now, from, reportId }) {
  const tokens = await deviceTokensOf(user._id);
  const updated = await User.findOneAndUpdate(
    { _id: user._id, role: { $ne: 'admin' }, status: from },
    {
      $set: { status: 'suspended', suspendedReasonCode: reasonCode, suspendedReason: reason, suspendedAt: now, suspendedBy: adminId },
      $unset: { deviceTokens: 1, suspensionScheduledAt: 1 },
    },
    { returnDocument: 'after' }
  );
  if (!updated) return null;
  await signOutDevicesQuietly(tokens);
  if (stall) {
    await Listing.updateMany({ vendor: stall._id }, { $set: { vendorSuspended: true } });
    notificationService.listingsChangedQuietly();
  }
  await AdminAction.create({
    targetType: 'user', action: 'suspend', admin: adminId, adminName,
    user: user._id, userName: user.name, stallName: stall?.stallName, reasonCode, reason, report: reportId,
  });
  sendQuietly(() => emailService.sendAccountSuspendedEmail(user.email, user.name, reason, SUPPORT_EMAIL));
  return updated;
}

const ownStall = (user) => (user.role === 'vendor' ? Vendor.findOne({ user: user._id }).select('_id stallName').lean() : null);

// A scheduled suspension takes effect once the account has no active orders left. Checked whenever
// the account or an admin looks at it, since the server may sleep and can't keep a timer.
async function applyDueSuspension(user, now = new Date()) {
  if (user?.status !== 'suspension_scheduled') return user;
  const stall = await ownStall(user);
  if (await countActiveOrdersOf(user, stall, now)) return user;
  const admin = user.suspendedBy ? await User.findById(user.suspendedBy).select('name').lean() : null;
  const updated = await suspendNow({
    user, stall, reasonCode: user.suspendedReasonCode, reason: user.suspendedReason,
    adminId: user.suspendedBy, adminName: admin?.name, now, from: 'suspension_scheduled',
  });
  return updated ?? (await User.findById(user._id));
}

// whenOrdersEnd: with active orders, schedule the suspension instead of refusing it.
async function suspendUser({ id, admin, reasonCode, note, whenOrdersEnd = false, reportId, now = new Date() }) {
  if (!mongoose.isValidObjectId(id)) return { status: 404 };
  const user = await User.findById(id);
  if (!user) return { status: 404 };
  if (user.role === 'admin') return { status: 403, error: "Admin accounts can't be suspended." };
  const reasons = accountReasonsFor(user.role);
  const invalid = moderationReasonError(reasons, reasonCode, note);
  if (invalid) return { status: 400, error: invalid };
  if (user.status === 'suspended') return { status: 409, error: 'This account is already suspended.' };

  const stall = await ownStall(user);
  const reason = reasonTextOf(reasons, reasonCode, note);
  const activeOrders = await countActiveOrdersOf(user, stall, now);
  if (activeOrders && user.status === 'suspension_scheduled') {
    return { status: 409, error: 'This account is already set to be suspended once its orders are completed.' };
  }
  if (activeOrders && !whenOrdersEnd) {
    return {
      status: 409,
      code: 'ACTIVE_ORDERS',
      activeOrderCount: activeOrders,
      lastPickupEnd: await lastActivePickup(user, stall, now),
      error: `This account has ${plural(activeOrders, 'active order')}. You can suspend it once pickup has ended for all of them.`,
    };
  }

  if (activeOrders) {
    const scheduled = await User.findOneAndUpdate(
      { _id: user._id, role: { $ne: 'admin' }, status: { $nin: SUSPENDED_STATUSES } },
      {
        $set: {
          status: 'suspension_scheduled', suspendedReasonCode: reasonCode, suspendedReason: reason,
          suspendedBy: admin._id, suspensionScheduledAt: now,
        },
      },
      { returnDocument: 'after' }
    );
    if (!scheduled) return { status: 409, error: 'This account changed. Open it again and retry.' };
    if (stall) {
      await Listing.updateMany({ vendor: stall._id }, { $set: { vendorSuspended: true } });
      notificationService.listingsChangedQuietly();
    }
    await AdminAction.create({
      targetType: 'user', action: 'schedule_suspension', admin: admin._id, adminName: admin.name,
      user: user._id, userName: user.name, stallName: stall?.stallName, reasonCode, reason, report: reportId,
    });
    tellQuietly(scheduledNotice(user, reason));
    return { status: 200 };
  }

  const updated = await suspendNow({
    user, stall, reasonCode, reason, adminId: admin._id, adminName: admin.name, now,
    from: { $ne: 'suspended' }, reportId,
  });
  if (!updated) return { status: 409, error: 'This account is already suspended.' };
  return { status: 200 };
}

function noteError(note) {
  if (note === undefined || note === null) return null;
  if (typeof note !== 'string') return 'Write the note as text.';
  if (note.trim().length > MAX_MODERATION_NOTE) return `Keep the note to ${MAX_MODERATION_NOTE} characters.`;
  return null;
}

// Lifts a suspension, or cancels one that is still waiting for orders to end.
async function unsuspendUser({ id, admin, note }) {
  const invalid = noteError(note);
  if (invalid) return { status: 400, error: invalid };
  if (!mongoose.isValidObjectId(id)) return { status: 404 };
  const before = await User.findOneAndUpdate(
    { _id: id, status: { $in: SUSPENDED_STATUSES } },
    {
      $set: { status: 'active' },
      $unset: { suspendedReasonCode: 1, suspendedReason: 1, suspendedAt: 1, suspendedBy: 1, suspensionScheduledAt: 1 },
    },
    { returnDocument: 'before' }
  );
  if (!before) {
    const current = await User.findById(id);
    if (!current) return { status: 404 };
    return { status: 409, error: "This account isn't suspended." };
  }

  const wasScheduled = before.status === 'suspension_scheduled';
  const stall = await ownStall(before);
  if (stall) {
    await Listing.updateMany({ vendor: stall._id }, { $unset: { vendorSuspended: 1 } });
    notificationService.listingsChangedQuietly();
  }
  await AdminAction.create({
    targetType: 'user', action: wasScheduled ? 'cancel_suspension' : 'unsuspend', admin: admin._id, adminName: admin.name,
    user: before._id, userName: before.name, stallName: stall?.stallName, reason: note?.trim() || undefined,
  });
  if (wasScheduled) tellQuietly(cancelledNotice(before));
  else sendQuietly(() => emailService.sendAccountRestoredEmail(before.email, before.name));
  return { status: 200 };
}

module.exports = {
  SUSPENDED_STATUSES,
  plural,
  noteError,
  countActiveOrdersOf,
  lastActivePickup,
  applyDueSuspension,
  suspendUser,
  unsuspendUser,
};
