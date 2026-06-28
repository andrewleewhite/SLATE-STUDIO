# Slate — Studio Production Manager

Single-file web app for running an in-house brand photo studio: jobs, shot lists,
samples, crew, calendar, file naming, and delivery. Built by Andrew White.

## Stack
- `index.html` — the entire app (HTML, CSS, vanilla JS in one file)
- Supabase — auth (magic link) and per-user data storage, accessed from the client
  with a publishable key (row-level security enforces per-user access)
- Netlify — static hosting, auto-deploys on push to `main`

There is no build step. The app loads its libraries (supabase-js, SheetJS) from a CDN.

## Run locally
Open `index.html` in a browser, or serve the folder:
```
python3 -m http.server 8000
# then visit http://localhost:8000
```

## Deploy
Netlify is connected to this repo. Any push to `main` redeploys automatically.
```
git add -A
git commit -m "describe what changed"
git push
```

## Backend
- Supabase project: SLATE STUDIO (`majcjhcscuznthwtvibz`)
- Tables: jobs, shots, samples, crew, calendar_events, settings (all RLS, per-user)
- Schema lives in `schema.sql`

## Notes
- The publishable key in `index.html` is safe to commit. Never commit a service_role
  key or any `sb_secret_...` value.
