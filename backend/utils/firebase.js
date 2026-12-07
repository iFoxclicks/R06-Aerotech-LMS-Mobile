import { initializeApp, getApps, cert } from "firebase-admin/app";
import { getMessaging as adminGetMessaging } from "firebase-admin/messaging";

let messaging = null;
let attempted = false;

// Lazy init: this module is imported before dotenv.config() runs (ES module
// imports are hoisted), so process.env is not populated yet at import time.
// Resolve the messaging instance on first actual use instead.
export function getMessaging() {
  if (messaging !== null || attempted) return messaging;
  attempted = true;

  const raw = process.env.FIREBASE_SERVICE_ACCOUNT;
  if (!raw) {
    console.warn("FIREBASE_SERVICE_ACCOUNT not set: push notifications are disabled.");
    return null;
  }

  try {
    const serviceAccount = JSON.parse(raw);
    // Some hosts store the key's newlines as literal "\n" text
    serviceAccount.private_key = serviceAccount.private_key.replace(/\\n/g, "\n");

    const app = getApps().length ? getApps()[0] : initializeApp({ credential: cert(serviceAccount) });
    messaging = adminGetMessaging(app);
  } catch (err) {
    console.error("FIREBASE INIT FAILED:", err.message);
  }
  return messaging;
}
