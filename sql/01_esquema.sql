-- =========================================================
-- Caja Fácil · esquema de base de datos (Supabase / Postgres)
-- Pegar completo en: SQL Editor → New query → Run
-- Se puede volver a correr sin romper nada.
-- =========================================================

-- ---------- Tablas ----------
create table if not exists public.perfiles (
  user_id      uuid primary key references auth.users on delete cascade,
  negocio      text not null default '',
  productos    jsonb not null default '[]'::jsonb,   -- [{id, nombre, precio}]
  activo       boolean not null default true,        -- false = cuenta suspendida
  acepto_aviso timestamptz,
  creado       timestamptz not null default now(),
  actualizado  timestamptz not null default now()
);

create table if not exists public.ventas (
  user_id  uuid not null default auth.uid() references auth.users on delete cascade,
  id       bigint not null,                          -- generado en el celular
  fecha    date not null,
  hora     text,
  total    numeric(12,2) not null,
  pago     numeric(12,2) not null default 0,
  items    jsonb not null default '[]'::jsonb,       -- [{id, nombre, cant, precio}]
  borrado  boolean not null default false,           -- nunca se borra de verdad
  creado   timestamptz not null default now(),
  primary key (user_id, id)
);

create table if not exists public.gastos (
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  id          bigint not null,
  tipo        text not null check (tipo in ('gasto','inversion')),
  fecha       date not null,
  categoria   text not null default 'Otro',
  descripcion text not null default '',
  monto       numeric(12,2) not null,
  de_caja     boolean not null default false,
  borrado     boolean not null default false,
  creado      timestamptz not null default now(),
  primary key (user_id, id)
);

create table if not exists public.cortes (
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  fecha       date not null,
  conteo      jsonb not null default '{}'::jsonb,    -- {"b500":2,"m20":3,...}
  fondo       numeric(12,2) not null default 0,
  contado     numeric(12,2) not null default 0,
  actualizado timestamptz not null default now(),
  primary key (user_id, fecha)
);

create index if not exists ventas_fecha_idx on public.ventas (fecha);
create index if not exists gastos_fecha_idx on public.gastos (fecha);

-- ---------- Perfil automático al registrarse ----------
create or replace function public.crear_perfil()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.perfiles (user_id, negocio, acepto_aviso)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'negocio', ''),
    case when new.raw_user_meta_data ? 'acepto_aviso' then now() end
  )
  on conflict (user_id) do nothing;
  return new;
end $$;

drop trigger if exists al_registrarse on auth.users;
create trigger al_registrarse after insert on auth.users
  for each row execute function public.crear_perfil();

-- ¿La cuenta del usuario actual está activa?
create or replace function public.cuenta_activa()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select activo from public.perfiles where user_id = auth.uid()), false)
$$;

-- ---------- Seguridad: cada locatario solo ve y escribe lo suyo ----------
alter table public.perfiles enable row level security;
alter table public.ventas   enable row level security;
alter table public.gastos   enable row level security;
alter table public.cortes   enable row level security;

-- Nadie sin sesión entra; nadie borra desde la app.
revoke all on public.perfiles, public.ventas, public.gastos, public.cortes from anon;
revoke delete on public.perfiles, public.ventas, public.gastos, public.cortes from authenticated;
-- El locatario no puede reactivar su cuenta ni cambiar su fecha de alta.
revoke insert, update on public.perfiles from authenticated;
grant select on public.perfiles to authenticated;
grant update (negocio, productos, actualizado) on public.perfiles to authenticated;
grant select, insert, update on public.ventas, public.gastos, public.cortes to authenticated;

drop policy if exists "perfil propio leer"      on public.perfiles;
drop policy if exists "perfil propio editar"    on public.perfiles;
create policy "perfil propio leer"   on public.perfiles for select to authenticated using (user_id = auth.uid());
create policy "perfil propio editar" on public.perfiles for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

do $$
declare t text;
begin
  foreach t in array array['ventas','gastos','cortes'] loop
    execute format('drop policy if exists "propio leer" on public.%I', t);
    execute format('drop policy if exists "propio crear" on public.%I', t);
    execute format('drop policy if exists "propio editar" on public.%I', t);
    execute format('create policy "propio leer" on public.%I for select to authenticated using (user_id = auth.uid())', t);
    execute format('create policy "propio crear" on public.%I for insert to authenticated with check (user_id = auth.uid() and public.cuenta_activa())', t);
    execute format('create policy "propio editar" on public.%I for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid() and public.cuenta_activa())', t);
  end loop;
end $$;

-- ---------- Vistas para tus análisis ----------
-- security_invoker: desde la app cada locatario solo ve lo suyo;
-- tú, desde el panel de Supabase (SQL Editor / Table Editor), ves a todos.
create or replace view public.resumen_diario with (security_invoker = true) as
select p.user_id, p.negocio, d.fecha,
       coalesce(v.ventas, 0)     as ventas,
       coalesce(v.num_ventas, 0) as num_ventas,
       coalesce(g.gastos, 0)     as gastos,
       coalesce(v.ventas, 0) - coalesce(g.gastos, 0) as utilidad
from public.perfiles p
join (
  select user_id, fecha from public.ventas where not borrado
  union
  select user_id, fecha from public.gastos where not borrado and tipo = 'gasto'
) d on d.user_id = p.user_id
left join (
  select user_id, fecha, sum(total) as ventas, count(*) as num_ventas
  from public.ventas where not borrado group by 1, 2
) v on v.user_id = d.user_id and v.fecha = d.fecha
left join (
  select user_id, fecha, sum(monto) as gastos
  from public.gastos where not borrado and tipo = 'gasto' group by 1, 2
) g on g.user_id = d.user_id and g.fecha = d.fecha;

create or replace view public.productos_vendidos with (security_invoker = true) as
select v.user_id, p.negocio, v.fecha,
       i->>'nombre'                          as producto,
       (i->>'cant')::numeric                 as cantidad,
       (i->>'cant')::numeric * (i->>'precio')::numeric as importe
from public.ventas v
join public.perfiles p on p.user_id = v.user_id
cross join lateral jsonb_array_elements(v.items) i
where not v.borrado;

grant select on public.resumen_diario, public.productos_vendidos to authenticated;
revoke all on public.resumen_diario, public.productos_vendidos from anon;
