# HomeLink Kenya

A full-stack rental marketplace starter for Kenya. Frontend: React + Vite. Backend: Supabase Auth, PostgreSQL, RLS and Storage. Payments: Safaricom Daraja STK Push through Supabase Edge Functions.

## Included
- Responsive HomeLink Kenya interface, PWA manifest and sample property catalogue.
- Tenant/landlord sign-up and sign-in (requires Supabase credentials).
- Search by county, estate, property type and maximum rent; sorting by rent/views.
- Property details, favourites, landlord listing form and dashboards.
- Subscription pricing placeholders: tenant KES 300/month; landlord KES 800/month.
- Server-side M-Pesa STK Push and callback functions. The app never receives or stores an M-Pesa PIN.
- Database schema with RLS policies for profiles, listings, subscriptions, payments, messages, favourites and saved searches.

## Run locally
1. Install Node.js 20 or newer.
2. `npm install`
3. Copy `.env.example` to `.env` and fill in your Supabase project URL and anon key.
4. `npm run dev`
5. `npm run build` to create the production site in `dist/`.

Without Supabase credentials the UI runs in browse/demo mode. Real authentication, persistence, listing publication and payment activation require backend setup.

## Supabase setup
1. Create a Supabase project.
2. Open SQL Editor and run `supabase/migrations/0001_initial_schema.sql`.
3. Copy Project URL and anon/public key into `.env`.
4. In Authentication settings, configure your production site URL and email confirmation/redirect URLs.
5. Deploy the two Edge Functions:

```bash
supabase login
supabase link --project-ref YOUR_PROJECT_REF
supabase functions deploy mpesa-stk
supabase functions deploy mpesa-callback --no-verify-jwt
```

6. Configure Edge Function secrets (never put these in frontend `.env`):

```bash
supabase secrets set MPESA_ENV=sandbox
supabase secrets set MPESA_CONSUMER_KEY=... MPESA_CONSUMER_SECRET=...
supabase secrets set MPESA_SHORTCODE=... MPESA_PASSKEY=...
supabase secrets set MPESA_CALLBACK_URL=https://YOUR_PROJECT_REF.supabase.co/functions/v1/mpesa-callback
supabase secrets set TENANT_PLAN_KES=300 LANDLORD_PLAN_KES=800
```

For live payments, use Safaricom Daraja production credentials and the production base URL. Register the callback URL with the Daraja app. Test using Safaricom's sandbox first. Confirm callback authenticity using Safaricom's supported validation/security approach before production launch; also add idempotency/reconciliation and monitoring before accepting real money.

## Netlify deployment
- Push this folder to a private/public GitHub repository.
- In Netlify, import the repository.
- Build command: `npm run build`; publish directory: `dist`.
- Add `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` under Site configuration → Environment variables.
- Add an SPA fallback redirect (see `public/_redirects`) and redeploy.
- Add your Netlify URL to Supabase Auth redirect URL allowlist.

## Important production work still required
This is a functional MVP foundation, not a certified production rental/payment service. Before public launch: complete M-Pesa business onboarding and callback verification; implement card checkout through a PCI-compliant provider; add secure image upload UI; implement tenant/landlord inbox UI and saved-search alerts; build admin moderation and dispute/reporting tools; add subscription cancellation/renewal automation and reconciliation; add property/identity verification and privacy/terms pages; test RLS policies and abuse/rate limiting. Do not claim a landlord or property is verified until checks have actually been completed.

## Subscription behaviour
Current plan prices are editable placeholders (KES 300 tenant / KES 800 landlord). STK Push creates a pending subscription; the callback activates it only after a successful matching payment result. The callback currently matches the checkout reference and amount but must be hardened with Safaricom-supported callback validation, replay protection and idempotent event processing before production.
