# R06 CRM for the Flutter app (+ protected backend)

Everything new is in separate files. Existing files get 6 tiny edits (shown in `all-existing-file-edits.patch`).

## 1. Backend (mobile backend, `R06_Aerotech_LMS_Mobile_Flutter-3/backend`)
Copy the `backend/` folder of this zip over yours:
- `models/crmModels.js`        REPLACES the old copy (adds extra numbers + linked LMS users, same as web)
- `middleware/crmAuth.js`      new
- `middleware/crmGuard.js`     new: masks numbers/e-mails for staff, blocks bulk import/delete/numeric search
- `controllers/crmController.js` new (web logic + capped lists + `revealNumber`)
- `routes/crmRoutes.js`        new
- `server.js`                  add 2 lines (see patch): import crmRoutes and `app.use("/api/crm", ...)`
No new npm packages. Uses the same MongoDB, so existing web CRM leads/staff appear.
Optional: `CRM_REVEAL_PER_HOUR=60` in `.env` (dial limit per executive).

## 2. Flutter (`.../frontend`)
Copy `frontend/lib/` of this zip into yours (new files only):
`services/crm_api.dart`, `state/crm_session.dart`, `screens/crm/*` (9 files).
Small edits (all in the patch):
- `pubspec.yaml`: add `flutter_phone_direct_caller: ^2.1.1`, `lucide_icons: ^0.257.0` then `flutter pub get`
- `AndroidManifest.xml`: `CALL_PHONE` permission + `tel`/`https` queries
- `landing_screen.dart`: "CRM Staff Login" button
- `main.dart`: restores a saved CRM staff login
- `portal_shell.dart`: Master drawer gets a "CRM" group -> "CRM Portal"
iOS: add `tel`, `whatsapp` to `LSApplicationQueriesSchemes` in Info.plist.

Apply the patch automatically (from the folder that contains `frontend/` and `backend/`):
`patch -p1 < all-existing-file-edits.patch`

## 3. Demo logins (same as web seed, password `crm@123`)
priya@r06crm.com, arjun@r06crm.com, divya@r06crm.com (executives), crmadmin@r06crm.com (admin).
LMS Master gets admin rights through Drawer -> CRM -> CRM Portal.

## What staff can and cannot do
- Numbers/e-mails arrive masked from the server (`••••••••10`); a number is released only by `POST /leads/:id/reveal` when they tap Call/WhatsApp (rate limited, logged on the lead, never stored in the app).
- No export, share, copy or download of leads; executives cannot delete leads, bulk import, edit phone/e-mail, or search by digits.
- FLAG_SECURE blocks screenshots/recording on Android; iOS covers the screen while recording.
- Call flow: Call -> phone places the call -> back in the app, log outcome/notes/follow-up/stage.

## Honest limits
- The phone's own call log will still show a number that was dialled. To hide numbers completely, route calls through a telephony bridge (Exotel/Twilio click-to-call); `reveal` is the single place to change.
- Not compiled here (no Flutter SDK in my sandbox). Run `flutter analyze`; if a Lucide icon name differs in your package version, fix it in `CrmIcons` (crm_ui.dart), the only place icons are named.
- Web-only for now: Excel bulk import and pipeline stage editor.
