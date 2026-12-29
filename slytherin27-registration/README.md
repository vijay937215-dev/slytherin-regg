# SLYTHERIN'27 — WIE Technical Events Registration Website

**Jeppiaar Engineering College | Venue: CSE Lab**

## Files Included

1. `index.html` — Single-file frontend containing both the **Participant Portal** and the **Admin Dashboard**, with:
   - Cinematic 6-second emerald green snake & crimson smoke intro (with Skip Intro) and persistent background animations
   - Home Page with College / IEEE / WIE logo & Event Poster placeholders
   - Event Details Page (Blind Code, Code Swap, Maze Challenge) with `READ MORE` modals
   - Participant Registration Form with IEEE Membership Verification & configurable Fee Basis (`per_team` / `per_person`)
   - Official Payment Page (`Vijay` / `vijay937215@okicici`) with screenshot preview & upload
   - Registration Success Page with unique Registration ID & Official WhatsApp Group link
   - Secure Admin Portal (Supabase Auth, 8 stat cards, search/filters, IEEE verification, Payment signed-URL verification, Approval rules, CSV export, Delete, Event Settings)
2. `supabase_setup.sql` — Complete PostgreSQL schema (`registrations`, `admin_users`, `event_settings`), RLS policies, anti-spoofing trigger, and Storage buckets (`payment-screenshots`, `event-assets`, `official-qr`).

## Setup Instructions

1. **Place the Official Vijay UPI QR Image**:
   - Save your exact original Vijay UPI QR image (unmodified) as:
     `assets/vijay-upi-qr.png`
   - Or upload it later via **Admin Portal → Event Settings → Update Official Payment QR Image** (stored in Supabase Storage `official-qr` bucket).
2. **Run Supabase SQL Setup**:
   - Open your Supabase Project → **SQL Editor** → paste and run `supabase_setup.sql`.
3. **Create Your Admin Account**:
   - In Supabase Dashboard → **Authentication → Users**, create your admin user (e.g., `admin@jeppiaar.edu`).
   - Copy their User UID and run in SQL Editor:
     ```sql
     INSERT INTO public.admin_users (id, email, role)
     VALUES ('<USER-UUID-HERE>', 'admin@jeppiaar.edu', 'super_admin');
     ```
4. **Connect Frontend to Supabase**:
   - Either replace `YOUR_SUPABASE_URL` and `YOUR_SUPABASE_ANON_KEY` in `index.html`, or click **CONFIGURE SUPABASE** in the top banner when opening `index.html`.
5. **Serve Locally**:
   - Serve the directory with any static server (e.g., `npx serve .` or `python -m http.server 8080`).
