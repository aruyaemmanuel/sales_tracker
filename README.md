# Sales Tracker (hosted, offline-first)

Static frontend + Supabase (Postgres, Auth, Row Level Security). No custom server to run.

## Files
- `index.html` the whole app
- `config.js` your Supabase URL + anon key (you fill this in)
- `sw.js`, `manifest.webmanifest`, `icon.svg` offline support and "Add to Home Screen"
- `supabase/schema.sql` database, security rules and team functions

## Setup
1. Create a project at supabase.com.
2. SQL Editor: paste and run `supabase/schema.sql` once.
3. Authentication > Providers > Email: for the simplest start, turn OFF "Confirm email".
   If you leave it on, new users must click the email link before their first login.
4. Project Settings > API: copy the Project URL and the **anon** key into `config.js`.
   Never use the service_role key in the app.
5. Upload this folder to Netlify, Vercel or Cloudflare Pages. It must be served over HTTPS
   (needed for phone lock and offline mode). Open the site, sign up, set up your menu.

## Roles
- **owner**: everything, plus adds staff (Manager Controls > Team).
- **manager**: menu and prices, voids and comps, reports, closing the shift.
- **staff**: sell and take payments.
To add staff: they sign up (leave business name blank), then the owner adds their email.

## How offline works
Every sale is saved on the phone first and shows "N waiting to sync". When the phone is online
(or every 30 seconds) the app pulls other devices' changes, then pushes its own. Records have unique IDs,
so retries never duplicate. Sales, payments and stock moves only ever get added, so two phones merge cleanly.

## Known limits
- Logging in needs internet once. After that the app opens offline from the saved profile (guarded by phone lock if on).
- Two phones can sell the last item while offline, so stock can go negative. Check stock after syncing.
- A brand-new device pulls only the current shift's bills; unpaid tabs from earlier shifts stay on the phone that opened them.
- Unsynced data lives only in that phone's browser. If it is cleared before syncing, it is lost.
- A business has one owner login for now; one account belongs to one business.
