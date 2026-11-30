# Move to a NEW Supabase account / project

Only for a new, EMPTY project. Old data is not copied (export it separately if needed).

## 1. Create the project
Supabase dashboard (new account) -> New project. Note: **Project ref** (`abcd...` in the URL),
**anon key**, **service_role key** (Project Settings -> API).

## 2. Database + buckets: run `supabase/full_setup.sql`
SQL Editor -> New query -> paste the whole file -> Run. (It is `schema.sql` + all 10 migrations in order;
tested on a clean Postgres: 0 errors, 61 tables, anon/authenticated have no table rights.)
It also creates the 5 storage buckets (all private after the lockdown part):
`avatars`, `child-avatars`, `receipts`, `documents`, `moments`.
Check: Storage shows the 5 buckets, all "Private".

Then: Authentication -> Sign In / Providers -> **turn OFF "Allow new users to sign up"**.

## 3. Login CLI + link
```powershell
cd "d:\ouderapp_react 20-11"
npx supabase login
npx supabase link --project-ref <NEW_REF>
```

## 4. Secrets (SUPABASE_URL / SERVICE_ROLE_KEY are automatic - do NOT set)
```powershell
# links in e-mails (your deployed web app URL) + allowed origins
npx supabase secrets set PUBLIC_APP_URL=https://<your-app-url>
npx supabase secrets set APP_ORIGINS="https://<your-app-url>,http://localhost:5173"

# e-mail: SMTP (Resend SMTP shown) and/or Resend API
npx supabase secrets set SMTP_HOST=smtp.resend.com SMTP_PORT=465 SMTP_USER=resend SMTP_PASS=<re_xxx> SMTP_FROM="Ouderschap & Co <noreply@your-domain>"
npx supabase secrets set RESEND_API_KEY=<re_xxx>
npx supabase secrets set SUPPORT_EMAIL=<support@your-domain>

# AI
npx supabase secrets set OPENAI_API_KEY=<sk-xxx>
# optional: OPENAI_MODEL=gpt-4o-mini OPENAI_TRANSCRIBE_MODEL=whisper-1 AI_RATE_PER_MINUTE=20 AI_RATE_PER_DAY=300

# handover reminders cron (min 32 chars)
npx supabase secrets set HANDOVER_CRON_SECRET=<random-32+-chars> HANDOVER_EVENING_TIME=19:00

npx supabase secrets list
```
PowerShell random secret: `-join ((48..57)+(97..122) | Get-Random -Count 40 | % {[char]$_})`

## 5. Deploy all edge functions
```powershell
npx supabase functions deploy --no-verify-jwt --project-ref <NEW_REF>
npx supabase functions list
```
(33 functions; `config.toml` already sets verify_jwt=false.)

## 6. Schedule handover reminders (every 15 min)
Dashboard cron job calling `.../functions/v1/handover-reminders` with header
`x-cron-secret: <HANDOVER_CRON_SECRET>`, or pg_cron/pg_net per `DEPLOY-RELEASE-2026-11.md` section 4.

## 7. Frontend env (`.env` and `.env.local`)
```
VITE_SUPABASE_URL=https://<NEW_REF>.supabase.co
VITE_SUPABASE_ANON_KEY=<NEW_ANON_KEY>
```
Rebuild/redeploy the web app (`npm run build`) with these two variables on your host.
Never put secrets in a `VITE_*` variable.

## 8. Smoke test
```powershell
curl "https://<NEW_REF>.supabase.co/rest/v1/profiles?select=*" -H "apikey: <ANON_KEY>"   # must be permission denied
```
Then sign up in the app and check that the verification e-mail arrives.
