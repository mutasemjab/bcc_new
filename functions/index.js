/**
 * BCC Chat — Cloud Functions (2nd gen).
 *
 *  - generateAgoraToken : callable, mints short-lived Agora RTC tokens for call members only
 *  - onMessageCreated   : push notification for every new chat message
 *  - onCallCreated      : high-priority push to ring the callees
 *  - cleanupStatuses    : hourly purge of expired stories (+ their images)
 *  - sendScheduledMessages : every minute, sends due "send later" messages
 *  - onGroupInvite      : push when someone is invited to a group
 *
 * Agora credentials are read from functions/.env (server-side only, never shipped in the app):
 *   AGORA_APP_ID=...
 *   AGORA_APP_CERTIFICATE=...
 */
const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const { getStorage } = require("firebase-admin/storage");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentCreated, onDocumentWritten } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const logger = require("firebase-functions/logger");
const { RtcTokenBuilder, RtcRole } = require("agora-token");
const nodemailer = require("nodemailer");

initializeApp();
const db = getFirestore();

const TOKEN_TTL_SECONDS = 60 * 60 * 2; // 2 hours

// ───────────────────────────── Agora token ─────────────────────────────

exports.generateAgoraToken = onCall(
  { region: "us-central1" },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first.");

    const { channelName, uid } = request.data || {};
    if (typeof channelName !== "string" || !channelName || !Number.isInteger(uid) || uid <= 0) {
      throw new HttpsError("invalid-argument", "channelName (string) and uid (positive int) are required.");
    }

    // Only participants of the call may join its channel.
    const call = await db.collection("calls").doc(channelName).get();
    if (!call.exists || !(call.get("participants") || []).includes(request.auth.uid)) {
      throw new HttpsError("permission-denied", "You are not part of this call.");
    }

    const appId = process.env.AGORA_APP_ID || "";
    const certificate = process.env.AGORA_APP_CERTIFICATE || "";
    if (!certificate) {
      // Agora project in "testing mode" (App ID only) accepts an empty token.
      return { token: "" };
    }

    const token = RtcTokenBuilder.buildTokenWithUid(
      appId,
      certificate,
      channelName,
      uid,
      RtcRole.PUBLISHER,
      TOKEN_TTL_SECONDS,
      TOKEN_TTL_SECONDS,
    );
    return { token };
  },
);

// ─────────────────────────────── Helpers ───────────────────────────────

function previewOf(m) {
  if (m.deletedForEveryone) return "This message was deleted";
  if (m.viewOnce) return m.type === "audio" ? "① Voice message" : "① Photo";
  switch (m.type) {
    case "image": return m.text ? `📷 ${m.text}` : "📷 Photo";
    case "video": return m.text ? `🎬 ${m.text}` : "🎬 Video";
    case "audio": return "🎤 Voice message";
    case "file": return `📄 ${m.fileName || "Document"}`;
    case "location": return "📍 Location";
    case "sticker": return "💟 Sticker";
    case "poll": return `📊 ${(m.poll && m.poll.question) || "Poll"}`;
    default: return m.text || "";
  }
}

async function tokensFor(uids) {
  if (!uids.length) return [];
  const refs = uids.map((u) => db.collection("users").doc(u));
  const snaps = await db.getAll(...refs);
  return snaps.flatMap((s) => (s.exists ? s.get("fcmTokens") || [] : []).map((t) => ({ uid: s.id, token: t })));
}

/** Sends to many devices and prunes tokens that are no longer valid. */
async function sendToUsers(uids, buildMessage) {
  const entries = await tokensFor(uids);
  if (!entries.length) return;

  for (let i = 0; i < entries.length; i += 500) {
    const chunk = entries.slice(i, i + 500);
    const res = await getMessaging().sendEach(chunk.map((e) => ({ ...buildMessage(e.uid), token: e.token })));

    const stale = [];
    res.responses.forEach((r, idx) => {
      const code = r.error && r.error.code;
      if (code === "messaging/registration-token-not-registered" || code === "messaging/invalid-registration-token") {
        stale.push(chunk[idx]);
      }
    });
    await Promise.all(
      stale.map((e) => db.collection("users").doc(e.uid).update({ fcmTokens: FieldValue.arrayRemove(e.token) })),
    );
  }
}

// ───────────────────────────── New message ─────────────────────────────

exports.onMessageCreated = onDocumentCreated("chats/{chatId}/messages/{messageId}", async (event) => {
  const message = event.data && event.data.data();
  if (!message || message.type === "system") return;

  const { chatId } = event.params;
  const chatSnap = await db.collection("chats").doc(chatId).get();
  if (!chatSnap.exists) return;
  const chat = chatSnap.data();

  const muted = new Set(chat.mutedBy || []);
  // Media from an anonymous member waits for approval: tell the admins only.
  const audience = message.pendingApproval ? chat.admins || [] : chat.participants || [];
  const recipients = audience.filter((u) => u !== message.senderId && !muted.has(u));
  if (!recipients.length) return;

  const sender = await db.collection("users").doc(message.senderId).get();
  const alias = (chat.anonymous || {})[message.senderId];
  const senderName = alias || (sender.exists && sender.get("name")) || "New message";
  const title = chat.isGroup ? chat.name || "Group" : senderName;
  const body = message.pendingApproval
    ? `${senderName} sent ${previewOf(message)} — needs your approval`
    : chat.isGroup
      ? `${senderName}: ${previewOf(message)}`
      : previewOf(message);

  // Android: data-only, so the app builds one grouped (WhatsApp-style)
  // notification per chat — even when the app is closed.
  // iOS: a normal alert, stacked per chat by thread-id.
  await sendToUsers(recipients, (uid) => ({
    data: {
      type: "message",
      chatId,
      chatTitle: String(title),
      sender: String(senderName),
      body: previewOf(message).slice(0, 300),
      isGroup: chat.isGroup ? "true" : "false",
      sentAt: new Date().toISOString(),
    },
    android: { priority: "high" },
    apns: {
      headers: { "apns-priority": "10" },
      payload: {
        aps: {
          alert: { title, body: body.slice(0, 180) },
          sound: "default",
          "thread-id": chatId,
          badge: (chat.unread && chat.unread[uid]) || 1,
        },
      },
    },
  }));
});

// ─────────────────────────────── Ringing ───────────────────────────────

exports.onCallCreated = onDocumentCreated("calls/{callId}", async (event) => {
  const call = event.data && event.data.data();
  if (!call || call.status !== "ringing") return;

  const callees = (call.participants || []).filter((u) => u !== call.callerId);
  const kind = call.type === "video" ? "video" : "voice";
  const title = call.isGroup ? `${call.title}` : call.callerName;
  const body = call.isGroup ? `${call.callerName} started a group ${kind} call` : `Incoming ${kind} call`;

  await sendToUsers(callees, () => ({
    data: { type: "call", callId: event.params.callId, callType: kind, title: String(title), body },
    android: { priority: "high", ttl: 45 * 1000 },
    apns: {
      headers: { "apns-priority": "10", "apns-expiration": `${Math.floor(Date.now() / 1000) + 45}` },
      payload: { aps: { alert: { title, body }, sound: "default", "interruption-level": "time-sensitive" } },
    },
  }));
});

// ──────────────────────────── Story cleanup ────────────────────────────

exports.cleanupStatuses = onSchedule("every 60 minutes", async () => {
  const expired = await db.collection("statuses").where("expiresAt", "<", Timestamp.now()).limit(500).get();
  if (expired.empty) return;

  const bucket = getStorage().bucket();
  await Promise.all(
    expired.docs.map(async (doc) => {
      const url = doc.get("mediaUrl");
      if (url) {
        try {
          const path = decodeURIComponent(new URL(url).pathname.split("/o/")[1] || "");
          if (path) await bucket.file(path).delete({ ignoreNotFound: true });
        } catch (e) {
          logger.warn("Could not delete story media", { id: doc.id, error: String(e) });
        }
      }
      await doc.ref.delete();
    }),
  );
  logger.info(`Deleted ${expired.size} expired stories`);
});

// ─────────────────────── Disappearing messages (24h) ───────────────────────

/** Storage path from a Firebase download URL ("…/o/<encoded path>?…"). */
function storagePathOf(url) {
  try {
    return decodeURIComponent(new URL(url).pathname.split("/o/")[1] || "");
  } catch (_) {
    return "";
  }
}

/**
 * Every message (private and group) is deleted 24 hours after it was sent,
 * together with its photo / video / voice / file, and starred copies of it.
 */
exports.expireMessages = onSchedule({ schedule: "every 15 minutes", timeoutSeconds: 540 }, async () => {
  const cutoff = Timestamp.fromMillis(Date.now() - 24 * 60 * 60 * 1000);
  const bucket = getStorage().bucket();
  const started = Date.now();
  let deleted = 0;

  for (const group of ["messages", "starred"]) {
    const field = group === "messages" ? "createdAt" : "starredAt";
    // Loop in pages; stop well before the function timeout (next run continues).
    while (Date.now() - started < 480 * 1000) {
      const page = await db.collectionGroup(group).where(field, "<", cutoff).limit(400).get();
      if (page.empty) break;
      const batch = db.batch();
      for (const doc of page.docs) {
        const url = doc.get("mediaUrl");
        if (group === "messages" && typeof url === "string" && url.includes("/o/")) {
          const path = storagePathOf(url);
          if (path) bucket.file(path).delete({ ignoreNotFound: true }).catch(() => {});
        }
        batch.delete(doc.ref);
      }
      await batch.commit();
      deleted += page.size;
    }
  }
  if (deleted) logger.info(`Expired ${deleted} messages`);
});

// ───────────────────────── Scheduled messages ─────────────────────────

/** Mirrors the app's preview text for the chat list. */
function lastMessageFor(id, senderId, text) {
  return { id, senderId, type: "text", preview: text, createdAt: FieldValue.serverTimestamp() };
}

/**
 * Sends "send later" messages that are due. Each one is deleted in the same
 * transaction that writes the message, so the app and the server can never
 * both send it.
 */
exports.sendScheduledMessages = onSchedule("every 1 minutes", async () => {
  const due = await db.collectionGroup("scheduled").where("sendAt", "<=", Timestamp.now()).limit(200).get();
  for (const doc of due.docs) {
    const senderId = doc.ref.parent.parent.id;
    try {
      await db.runTransaction(async (tx) => {
        const fresh = await tx.get(doc.ref);
        if (!fresh.exists) return;
        const s = fresh.data();
        const chatRef = db.collection("chats").doc(s.chatId);
        const chat = await tx.get(chatRef);
        const participants = s.isGroup ? (chat.exists ? chat.get("participants") || [] : []) : s.participants || [];
        // All reads first (transaction rule), then writes.
        let blocked = false;
        if (!s.isGroup) {
          // Respect blocks made after the message was scheduled.
          const other = participants.find((u) => u !== senderId);
          if (other) {
            const [b1, b2] = await Promise.all([
              tx.get(db.doc(`users/${other}/blocked/${senderId}`)),
              tx.get(db.doc(`users/${senderId}/blocked/${other}`)),
            ]);
            blocked = b1.exists || b2.exists;
          }
        }
        tx.delete(doc.ref);
        if (!participants.includes(senderId) || blocked) return; // left the group / blocked since scheduling

        const msgRef = chatRef.collection("messages").doc();
        tx.set(msgRef, {
          senderId,
          type: "text",
          text: String(s.text || "").trim(),
          createdAt: FieldValue.serverTimestamp(),
          clientCreatedAt: Timestamp.now(),
          deliveredTo: [],
          readBy: [],
        });
        const unread = {};
        for (const p of participants) if (p !== senderId) unread[p] = FieldValue.increment(1);
        tx.set(
          chatRef,
          {
            ...(s.isGroup ? {} : { participants, isGroup: false }),
            lastMessage: lastMessageFor(msgRef.id, senderId, String(s.text || "").trim()),
            updatedAt: FieldValue.serverTimestamp(),
            unread,
          },
          { merge: true },
        );
      });
    } catch (e) {
      logger.warn("Scheduled message failed", { id: doc.id, error: String(e) });
    }
  }
});

// ─────────────────────────── Group invitations ───────────────────────────

/**
 * Sends invitation emails (optional). Configure in functions/.env:
 *   SMTP_USER=your.address@gmail.com
 *   SMTP_PASS=<16-letter Gmail "App password">
 *   DOWNLOAD_URL=https://play.google.com/store/apps/details?id=com.bccchat.ammar
 * Without SMTP settings nothing is sent here — admins can still send the
 * invitation from their own email app inside BCC Chat.
 */
async function sendInviteEmails(emails, groupName, inviterName) {
  const user = process.env.SMTP_USER;
  const pass = process.env.SMTP_PASS;
  if (!user || !pass || !emails.length) return;
  const download = process.env.DOWNLOAD_URL || "https://play.google.com/store/apps/details?id=com.bccchat.ammar";
  const transport = nodemailer.createTransport({ service: "gmail", auth: { user, pass } });
  const subject = `${inviterName} invited you to "${groupName}" on BCC Chat`;
  const text = [
    "Hi!",
    "",
    `${inviterName} invited you to join the group "${groupName}" on BCC Chat.`,
    "",
    `1) Download the app: ${download}`,
    "2) Sign up with THIS email address and confirm it.",
    "3) The group invitation will be waiting for you in the app.",
  ].join("\n");
  // One email per person so addresses stay private.
  for (const to of emails) {
    try {
      await transport.sendMail({ from: `BCC Chat <${user}>`, to, subject, text });
    } catch (e) {
      logger.warn("Invite email failed", { to, error: String(e) });
    }
  }
}

exports.onGroupInvite = onDocumentWritten("chats/{chatId}", async (event) => {
  const before = (event.data.before.exists && event.data.before.data()) || {};
  const after = (event.data.after.exists && event.data.after.data()) || null;
  if (!after || !after.isGroup) return;

  // New email-only invitations → invitation emails.
  const hadEmails = new Set(before.invitedEmails || []);
  const newEmails = (after.invitedEmails || []).filter((e) => !hadEmails.has(e));
  if (newEmails.length) {
    let inviterName = "Someone";
    if (after.createdBy) {
      const u = await db.collection("users").doc(after.createdBy).get();
      inviterName = (u.exists && u.get("name")) || inviterName;
    }
    await sendInviteEmails(newEmails, after.name || "a group", inviterName);
  }

  const was = new Set(before.invited || []);
  const fresh = (after.invited || []).filter((u) => !was.has(u));
  if (!fresh.length) return;

  // Group by inviter so each message names the right person.
  const byInviter = {};
  for (const uid of fresh) {
    const inviter = (after.invitedBy || {})[uid] || after.createdBy;
    (byInviter[inviter] = byInviter[inviter] || []).push(uid);
  }
  for (const [inviterId, uids] of Object.entries(byInviter)) {
    const alias = (after.anonymous || {})[inviterId];
    let inviterName = alias;
    if (!inviterName) {
      const u = await db.collection("users").doc(inviterId).get();
      inviterName = (u.exists && u.get("name")) || "Someone";
    }
    const title = after.name || "Group invitation";
    const body = `${inviterName} invited you to join the group`;
    await sendToUsers(uids, () => ({
      data: { type: "group_invite", chatId: event.params.chatId, title, body },
      android: { priority: "high" },
      apns: { payload: { aps: { alert: { title, body }, sound: "default" } } },
    }));
  }
});

// ─────────────────────── BCC Chat PRO — paid with PayPal ───────────────────────
// Keys live only on the server (functions/.env), never in the app.
//
// 1. The app (phone or web) calls createPaypalOrder → opens PayPal's page.
// 2. After paying, PayPal sends the buyer to <site>/paypal/return (Hosting →
//    the paypalReturn function), which takes the money, checks it, and marks
//    the account PRO. The app sees "pro" change on the account by itself.

const crypto = require("crypto");
const { onRequest } = require("firebase-functions/v2/https");

const PRO_PRICE_USD = "1.99";
const WEB_APP_URL = process.env.WEB_APP_URL || "https://bccnew-53344.web.app";

function paypalBase() {
  return process.env.PAYPAL_MODE === "sandbox" ? "https://api-m.sandbox.paypal.com" : "https://api-m.paypal.com";
}

async function paypalToken() {
  const id = process.env.PAYPAL_CLIENT_ID;
  const secret = process.env.PAYPAL_CLIENT_SECRET;
  if (!id || !secret) throw new HttpsError("failed-precondition", "PayPal is not set up yet.");
  const res = await fetch(`${paypalBase()}/v1/oauth2/token`, {
    method: "POST",
    headers: {
      Authorization: `Basic ${Buffer.from(`${id}:${secret}`).toString("base64")}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: "grant_type=client_credentials",
  });
  const json = await res.json();
  if (!res.ok || !json.access_token) {
    logger.error("PayPal auth failed", { status: res.status, error: json.error });
    throw new HttpsError("unavailable", "Could not reach PayPal. Try again later.");
  }
  return json.access_token;
}

/** Starts a $1.99 PayPal order for the signed-in account; returns PayPal's payment link. */
exports.createPaypalOrder = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");
  const from = request.data?.from === "web" ? "web" : "app";
  const token = await paypalToken();
  const res = await fetch(`${paypalBase()}/v2/checkout/orders`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      intent: "CAPTURE",
      purchase_units: [
        { description: "BCC Chat PRO (one-time)", custom_id: uid, amount: { currency_code: "USD", value: PRO_PRICE_USD } },
      ],
      application_context: {
        brand_name: "BCC Chat",
        user_action: "PAY_NOW",
        shipping_preference: "NO_SHIPPING",
        return_url: `${WEB_APP_URL}/paypal/return?from=${from}`,
        cancel_url: `${WEB_APP_URL}/paypal/cancel?from=${from}`,
      },
    }),
  });
  const order = await res.json();
  const approve = (order.links || []).find((l) => l.rel === "approve")?.href;
  if (!res.ok || !approve) {
    logger.error("PayPal order failed", { status: res.status, order });
    throw new HttpsError("unavailable", "Could not start the PayPal payment. Try again.");
  }
  return { orderId: order.id, approveUrl: approve };
});

/** Takes the money for an approved order and makes its account PRO. Safe to repeat. */
async function capturePro(orderId) {
  const token = await paypalToken();
  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };
  let order = await (await fetch(`${paypalBase()}/v2/checkout/orders/${orderId}`, { headers })).json();
  if (order.status === "APPROVED") {
    order = await (await fetch(`${paypalBase()}/v2/checkout/orders/${orderId}/capture`, { method: "POST", headers })).json();
  }
  const unit = order.purchase_units?.[0];
  const uid = unit?.custom_id;
  const capture = unit?.payments?.captures?.[0];
  const paid =
    typeof uid === "string" && uid.length > 0 &&
    order.status === "COMPLETED" &&
    capture?.status === "COMPLETED" &&
    capture.amount?.currency_code === "USD" &&
    capture.amount?.value === PRO_PRICE_USD;
  if (!paid) {
    logger.warn("PayPal order not paid", { orderId, status: order.status });
    return null;
  }
  const purchaseRef = db.collection("purchases").doc(crypto.createHash("sha256").update(`paypal:${orderId}`).digest("hex"));
  await db.runTransaction(async (tx) => {
    const existing = await tx.get(purchaseRef);
    if (!existing.exists) {
      tx.set(purchaseRef, { uid, platform: "paypal", orderId, captureId: capture.id, createdAt: FieldValue.serverTimestamp() });
    }
    tx.set(db.collection("users").doc(uid), { pro: true, proSince: FieldValue.serverTimestamp() }, { merge: true });
  });
  logger.info("PRO activated via PayPal", { uid, orderId });
  return uid;
}

function resultPage(ok, title, body) {
  const color = ok ? "#22C55E" : "#EF4444";
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>BCC Chat PRO</title>
<style>body{font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#F4F8FC;margin:0;
display:flex;min-height:100vh;align-items:center;justify-content:center;text-align:center}
.c{background:#fff;border-radius:24px;padding:36px 28px;max-width:360px;box-shadow:0 10px 40px #0001}
.i{width:72px;height:72px;border-radius:50%;background:${color};color:#fff;font-size:40px;line-height:72px;margin:0 auto 16px}
h1{font-size:22px;margin:0 0 8px}p{color:#555;line-height:1.6;margin:0}</style></head>
<body><div class="c"><div class="i">${ok ? "✓" : "!"}</div><h1>${title}</h1><p>${body}</p></div></body></html>`;
}

/** PayPal sends the buyer here after paying (or cancelling). */
exports.paypalReturn = onRequest(async (req, res) => {
  const from = req.query.from === "web" ? "web" : "app";
  const orderId = String(req.query.token || "");
  const cancelled = req.path.endsWith("/cancel");
  let ok = false;
  if (!cancelled && /^[A-Z0-9]{5,40}$/.test(orderId)) {
    try {
      ok = (await capturePro(orderId)) !== null;
    } catch (e) {
      logger.error("PayPal capture failed", { orderId, error: String(e) });
    }
  }
  if (from === "web") return res.redirect(`${WEB_APP_URL}/?paypal=${ok ? "done" : "failed"}`);
  res.set("Cache-Control", "no-store");
  if (ok) {
    return res.send(resultPage(true, "تم الدفع بنجاح 🎉", "حسابك الآن BCC Chat PRO.<br>ارجع إلى التطبيق — سيتم التفعيل تلقائياً."));
  }
  if (cancelled) {
    return res.send(resultPage(false, "تم إلغاء الدفع", "لم يتم خصم أي مبلغ. يمكنك العودة إلى التطبيق والمحاولة مرة أخرى."));
  }
  return res.send(resultPage(false, "لم يكتمل الدفع", "لم يتم تأكيد الدفع. ارجع إلى التطبيق وحاول مرة أخرى."));
});
