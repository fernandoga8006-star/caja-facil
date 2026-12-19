-- Caja Fácil · Panel de control (C.E.O_DATA)
-- Se corre DESPUÉS de 01_esquema.sql. Se puede correr varias veces.
--
-- Qué agrega:
--  * administradores: quién puede ver el panel. No se puede leer ni escribir desde la app.
--  * es_admin(): la app pregunta si la cuenta actual es administrador.
--  * reclamar_admin(codigo): el dueño de Caja Fácil se vuelve administrador con un código
--    de un solo uso. Solo funciona mientras NO exista ningún administrador.
--  * Lectura de todos los negocios para el administrador (nunca escritura de sus ventas).
--  * admin_negocios(hoy): lista de negocios con correo y totales.
--  * admin_estado(negocio, activo, motivo): suspender / reactivar, con bitácora.
--  * bitacora: quién hizo qué y cuándo.

begin;

create table if not exists public.administradores (
  user_id uuid primary key references auth.users on delete restrict,
  creado  timestamptz not null default now()
);

-- Código de un solo uso para el primer administrador (se guarda solo su huella sha256).
create table if not exists public.admin_codigo (
  id     int primary key default 1 check (id = 1),
  huella text not null
);

create table if not exists public.bitacora (
  id       bigserial primary key,
  admin_id uuid not null references auth.users on delete restrict,
  user_id  uuid references auth.users on delete restrict,   -- negocio afectado
  accion   text not null,
  detalle  jsonb not null default '{}'::jsonb,
  creado   timestamptz not null default now()
);
create index if not exists cf_bitacora_creado on public.bitacora (creado desc);

alter table public.administradores enable row level security;
alter table public.admin_codigo   enable row level security;
alter table public.bitacora       enable row level security;
revoke all on public.administradores, public.admin_codigo, public.bitacora from public, anon, authenticated;
revoke all on sequence public.bitacora_id_seq from public, anon, authenticated;

-- ¿La cuenta actual es administrador?
create or replace function public.es_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.administradores a where a.user_id = auth.uid())
$$;

-- El primer administrador: solo si aún no hay ninguno y el código coincide.
create or replace function public.reclamar_admin(p_codigo text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare yo uuid := auth.uid();
begin
  if yo is null then raise exception 'Inicia sesión primero' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(4242);
  if exists (select 1 from public.administradores) then
    raise exception 'El panel ya tiene dueño' using errcode = '42501';
  end if;
  if not exists (select 1 from public.admin_codigo c
                 where c.huella = encode(sha256(convert_to(coalesce(p_codigo, ''), 'UTF8')), 'hex')) then
    raise exception 'Código incorrecto' using errcode = '42501';
  end if;
  insert into public.administradores (user_id) values (yo);
  delete from public.admin_codigo;   -- ya no sirve
  insert into public.bitacora (admin_id, user_id, accion) values (yo, yo, 'admin_reclamado');
  return true;
end $$;

-- Lista de negocios para el panel. p_hoy = fecha del celular del administrador.
create or replace function public.admin_negocios(p_hoy date)
returns table (
  user_id uuid, negocio text, correo text, activo boolean, alta timestamptz,
  ultimo_acceso timestamptz, ultima_venta timestamptz, es_admin boolean,
  ventas_hoy numeric, num_hoy bigint, ventas_7 numeric, ventas_mes numeric,
  ventas_total numeric, num_total bigint, gastos_mes numeric, productos int
) language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.es_admin() then raise exception 'Solo C.E.O_DATA' using errcode = '42501'; end if;
  return query
  select p.user_id, p.negocio, u.email::text, p.activo, p.creado,
         u.last_sign_in_at, v.ultima,
         exists (select 1 from public.administradores a where a.user_id = p.user_id),
         coalesce(v.hoy, 0), coalesce(v.n_hoy, 0), coalesce(v.s7, 0), coalesce(v.mes, 0),
         coalesce(v.tot, 0), coalesce(v.n_tot, 0), coalesce(g.mes, 0),
         case when jsonb_typeof(p.productos) = 'array' then jsonb_array_length(p.productos) else 0 end
  from public.perfiles p
  join auth.users u on u.id = p.user_id
  left join lateral (
    select max(x.creado) as ultima,
           sum(x.total) filter (where x.fecha = p_hoy) as hoy,
           count(*)     filter (where x.fecha = p_hoy) as n_hoy,
           sum(x.total) filter (where x.fecha > p_hoy - 7 and x.fecha <= p_hoy) as s7,
           sum(x.total) filter (where x.fecha >= date_trunc('month', p_hoy)::date and x.fecha <= p_hoy) as mes,
           sum(x.total) as tot, count(*) as n_tot
    from public.ventas x where x.user_id = p.user_id and not x.borrado
  ) v on true
  left join lateral (
    select sum(y.monto) filter (where y.fecha >= date_trunc('month', p_hoy)::date and y.fecha <= p_hoy) as mes
    from public.gastos y where y.user_id = p.user_id and not y.borrado and y.tipo = 'gasto'
  ) g on true
  order by p.creado desc;
end $$;

-- Suspender o reactivar un negocio (queda en la bitácora).
create or replace function public.admin_estado(p_user uuid, p_activo boolean, p_motivo text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare yo uuid := auth.uid();
begin
  if not public.es_admin() then raise exception 'Solo C.E.O_DATA' using errcode = '42501'; end if;
  if p_activo is null then raise exception 'Falta el estado'; end if;
  if p_user = yo and not p_activo then raise exception 'No puedes suspender tu propia cuenta'; end if;
  update public.perfiles set activo = p_activo, actualizado = now() where user_id = p_user;
  if not found then raise exception 'No existe ese negocio'; end if;
  insert into public.bitacora (admin_id, user_id, accion, detalle)
  values (yo, p_user, case when p_activo then 'reactivar' else 'suspender' end,
          jsonb_build_object('motivo', left(coalesce(p_motivo, ''), 300)));
end $$;

revoke all on function public.es_admin(), public.reclamar_admin(text), public.admin_negocios(date),
  public.admin_estado(uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.es_admin(), public.reclamar_admin(text), public.admin_negocios(date),
  public.admin_estado(uuid, boolean, text) to authenticated;

-- El administrador LEE todo (para el detalle y los reportes); nunca escribe ventas ajenas.
do $$
declare t text;
begin
  foreach t in array array['perfiles','ventas','gastos','cortes'] loop
    execute format('drop policy if exists "admin leer" on public.%I', t);
    execute format('create policy "admin leer" on public.%I for select to authenticated
      using ((select public.es_admin()))', t);
  end loop;
end $$;

grant select on public.bitacora to authenticated;
drop policy if exists "admin leer" on public.bitacora;
create policy "admin leer" on public.bitacora for select to authenticated
  using ((select public.es_admin()));

commit;
