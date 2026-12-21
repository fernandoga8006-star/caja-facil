-- Caja Fácil · chat de soporte entre cada negocio y el administrador.
begin;
create table if not exists public.mensajes (
  id      bigserial primary key,
  user_id uuid not null references auth.users on delete restrict,   -- negocio de la conversación
  de      text not null check (de in ('cliente','soporte')),
  texto   text not null check (char_length(btrim(texto)) between 1 and 2000),
  creado  timestamptz not null default now(),
  leido   timestamptz
);
create index if not exists cf_mensajes_user on public.mensajes (user_id, creado desc);
create index if not exists cf_mensajes_sin_leer on public.mensajes (de, user_id) where leido is null;

alter table public.mensajes enable row level security;
revoke all on public.mensajes from public, anon, authenticated;
grant select, insert on public.mensajes to authenticated;
grant update (leido) on public.mensajes to authenticated;
grant usage, select on sequence public.mensajes_id_seq to authenticated;

drop policy if exists "cliente leer" on public.mensajes;
drop policy if exists "cliente escribir" on public.mensajes;
drop policy if exists "cliente marcar leido" on public.mensajes;
drop policy if exists "admin leer" on public.mensajes;
drop policy if exists "admin escribir" on public.mensajes;
drop policy if exists "admin marcar leido" on public.mensajes;
create policy "cliente leer" on public.mensajes for select to authenticated
  using (user_id = (select auth.uid()));
create policy "cliente escribir" on public.mensajes for insert to authenticated
  with check (user_id = (select auth.uid()) and de = 'cliente');
create policy "cliente marcar leido" on public.mensajes for update to authenticated
  using (user_id = (select auth.uid()) and de = 'soporte') with check (user_id = (select auth.uid()) and de = 'soporte');
create policy "admin leer" on public.mensajes for select to authenticated
  using ((select public.es_admin()));
create policy "admin escribir" on public.mensajes for insert to authenticated
  with check ((select public.es_admin()) and de = 'soporte');
create policy "admin marcar leido" on public.mensajes for update to authenticated
  using ((select public.es_admin()) and de = 'cliente') with check ((select public.es_admin()) and de = 'cliente');
commit;
