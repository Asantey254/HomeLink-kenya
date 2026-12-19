-- HomeLink Kenya: run this migration in the Supabase SQL editor.
create extension if not exists pgcrypto;
create type public.account_role as enum ('tenant','landlord','admin');
create type public.listing_status as enum ('draft','active','paused','rented','removed');
create type public.subscription_status as enum ('pending','active','past_due','cancelled','expired');

create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 full_name text not null default '', phone text, role public.account_role not null default 'tenant',
 avatar_url text, is_verified boolean not null default false,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 constraint kenya_phone_format check (phone is null or phone ~ '^\\+254[17][0-9]{8}$')
);
create table public.listings (
 id uuid primary key default gen_random_uuid(), landlord_id uuid not null references public.profiles(id) on delete cascade,
 title text not null, county text not null, estate text not null, property_type text not null,
 rent_kes integer not null check (rent_kes > 0), deposit_kes integer check (deposit_kes >= 0),
 bedrooms integer not null default 0, bathrooms integer not null default 0,
 description text not null, amenities text[] not null default '{}', photos text[] not null default '{}',
 status public.listing_status not null default 'draft', views integer not null default 0,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index listings_search_idx on public.listings(status,county,estate,property_type,rent_kes,created_at desc);
create table public.favorites (
 user_id uuid not null references public.profiles(id) on delete cascade,
 listing_id uuid not null references public.listings(id) on delete cascade,
 created_at timestamptz not null default now(), primary key(user_id,listing_id)
);
create table public.subscriptions (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 role public.account_role not null check (role in ('tenant','landlord')),
 plan_code text not null, amount_kes integer not null check (amount_kes > 0),
 status public.subscription_status not null default 'pending', provider text not null default 'mpesa',
 provider_checkout_id text unique, provider_receipt text, current_period_start timestamptz,
 current_period_end timestamptz, auto_renew boolean not null default false,
 created_at timestamptz not null default now()
);
create table public.payments (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 subscription_id uuid references public.subscriptions(id) on delete set null,
 amount_kes integer not null, currency text not null default 'KES', provider text not null,
 provider_reference text unique, phone text, status text not null default 'pending',
 raw_callback jsonb, created_at timestamptz not null default now()
);
create table public.messages (
 id uuid primary key default gen_random_uuid(), listing_id uuid not null references public.listings(id) on delete cascade,
 sender_id uuid not null references public.profiles(id) on delete cascade,
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 body text not null check (length(body) between 1 and 5000), read_at timestamptz,
 created_at timestamptz not null default now()
);
create table public.saved_searches (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 criteria jsonb not null default '{}', created_at timestamptz not null default now()
);

create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.profiles(id,full_name,phone,role)
 values(new.id,coalesce(new.raw_user_meta_data->>'full_name',''),new.raw_user_meta_data->>'phone',
 case when new.raw_user_meta_data->>'role'='landlord' then 'landlord'::public.account_role else 'tenant'::public.account_role end);
 return new;
end; $$;
create trigger on_auth_user_created after insert on auth.users for each row execute procedure public.handle_new_user();

create or replace function public.is_active_subscriber(uid uuid, wanted_role public.account_role)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.subscriptions s where s.user_id=uid and s.role=wanted_role and s.status='active' and s.current_period_end>now()); $$;
create or replace function public.increment_listing_views(listing_id uuid) returns void language sql security definer set search_path=public as $$
 update public.listings set views=views+1 where id=listing_id and status='active'; $$;

alter table public.profiles enable row level security;
alter table public.listings enable row level security;
alter table public.favorites enable row level security;
alter table public.subscriptions enable row level security;
alter table public.payments enable row level security;
alter table public.messages enable row level security;
alter table public.saved_searches enable row level security;
create policy "users read own profile only" on public.profiles for select to authenticated using (auth.uid()=id);
create policy "users update own profile" on public.profiles for update to authenticated using (auth.uid()=id) with check (auth.uid()=id);
create policy "public can view active listings" on public.listings for select using (status='active' or landlord_id=auth.uid());
create policy "landlords create listings" on public.listings for insert to authenticated with check (landlord_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role in ('landlord','admin')) and public.is_active_subscriber(auth.uid(),'landlord'));
create policy "landlords update own listings" on public.listings for update to authenticated using (landlord_id=auth.uid()) with check (landlord_id=auth.uid());
create policy "landlords delete own listings" on public.listings for delete to authenticated using (landlord_id=auth.uid());
create policy "users manage own favorites" on public.favorites for all to authenticated using (user_id=auth.uid()) with check (user_id=auth.uid());
create policy "users read own subscriptions" on public.subscriptions for select to authenticated using (user_id=auth.uid());
create policy "users read own payments" on public.payments for select to authenticated using (user_id=auth.uid());
create policy "subscribers can read messages" on public.messages for select to authenticated using (sender_id=auth.uid() or recipient_id=auth.uid());
create policy "active tenants can send listing messages" on public.messages for insert to authenticated with check (sender_id=auth.uid() and public.is_active_subscriber(auth.uid(),'tenant') and exists(select 1 from public.listings l where l.id=listing_id and l.status='active' and l.landlord_id=recipient_id));
create policy "users manage own saved searches" on public.saved_searches for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());

-- Storage bucket for listing photos. Set bucket to public for image delivery; uploads remain owner-scoped.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('property-photos','property-photos',true,5242880,array['image/jpeg','image/png','image/webp']) on conflict(id) do nothing;
create policy "authenticated users upload property photos" on storage.objects for insert to authenticated with check(bucket_id='property-photos' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "public reads property photos" on storage.objects for select using(bucket_id='property-photos');
create policy "owners delete property photos" on storage.objects for delete to authenticated using(bucket_id='property-photos' and (storage.foldername(name))[1]=auth.uid()::text);
