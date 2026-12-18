-- =========================================================
-- Caja Fácil · esquema de base de datos (Supabase / Postgres 15+)
-- Versión 2 · 2026-12-18 · incorpora la revisión de ChatGPT
--
-- Cómo instalar: SQL Editor → New query → pegar todo → Run.
-- Se puede volver a correr sin romper nada (idempotente):
--   · en un proyecto vacío crea todo;
--   · sobre la versión 1 la actualiza sin perder datos.
-- Todo va en una transacción: si algo falla, no cambia nada.
-- =========================================================
begin;

-- ---------- Tablas ----------
create table if not exists public.perfiles (
  user_id      uuid primary key references auth.users on delete restrict,
  negocio      text not null default '',
  productos    jsonb not null default '[]'::jsonb,   -- [{id, nombre, precio}]
  activo       boolean not null default true,        -- false = cuenta suspendida
  acepto_aviso timestamptz,                          -- cuándo aceptó el aviso de privacidad
  creado       timestamptz not null default now(),
  actualizado  timestamptz not null default now()
);
-- v2: versión del aviso de privacidad que aceptó (ej. '2026-12-v1').
alter table public.perfiles add column if not exists aviso_version text;

create table if not exists public.ventas (
  user_id  uuid not null default auth.uid() references auth.users on delete restrict,
  id       bigint not null,                          -- generado en el celular (ver index.html: nuevoId)
  fecha    date not null,                            -- día de negocio según el reloj del celular
  hora     text,
  total    numeric(12,2) not null,
  pago     numeric(12,2) not null default 0,         -- efectivo recibido (0 = no se capturó)
  items    jsonb not null default '[]'::jsonb,       -- [{id, nombre, cant, precio}]
  borrado  boolean not null default false,           -- borrado lógico desde la app
  creado   timestamptz not null default now(),
  primary key (user_id, id)
);

create table if not exists public.gastos (
  user_id     uuid not null default auth.uid() references auth.users on delete restrict,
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
  user_id     uuid not null default auth.uid() references auth.users on delete restrict,
  fecha       date not null,
  conteo      jsonb not null default '{}'::jsonb,    -- {"b500":2,"m20":3,...}
  fondo       numeric(12,2) not null default 0,
  contado     numeric(12,2) not null default 0,
  actualizado timestamptz not null default now(),
  primary key (user_id, fecha)
);

-- v2: conservar el historial. Borrar un usuario de Auth ya no borra sus datos:
-- Supabase rechaza el borrado mientras tenga perfil, ventas, gastos o cortes.
-- Para dar de baja a alguien se suspende (activo=false) y se anonimiza su perfil.
do $$
declare t text;
begin
  foreach t in array array['perfiles','ventas','gastos','cortes'] loop
    execute format('alter table public.%I drop constraint if exists %I', t, t || '_user_id_fkey');
    execute format('alter table public.%I add constraint %I foreign key (user_id) references auth.users(id) on delete restrict', t, t || '_user_id_fkey');
  end loop;
end $$;

-- v2: índices por negocio y día (las consultas siempre filtran por user_id por la seguridad).
drop index if exists public.ventas_fecha_idx;
drop index if exists public.gastos_fecha_idx;
create index if not exists cf_ventas_usuario_fecha on public.ventas (user_id, fecha) where not borrado;
create index if not exists cf_gastos_usuario_fecha on public.gastos (user_id, fecha) where not borrado;

-- ---------- Validación de datos (v2) ----------
-- Una línea de venta válida: objeto con nombre no vacío, cantidad > 0 y precio >= 0, ambos numéricos.
create or replace function public.cf_linea_valida(linea jsonb)
returns boolean language sql immutable set search_path = '' as $$
  -- CASE garantiza el orden: nunca convierte a número algo que no lo es.
  select case
    when jsonb_typeof(linea) <> 'object' then false
    when jsonb_typeof(linea->'nombre') is distinct from 'string' then false
    when btrim(linea->>'nombre') = '' then false
    when jsonb_typeof(linea->'cant') is distinct from 'number' then false
    when jsonb_typeof(linea->'precio') is distinct from 'number' then false
    else (linea->>'cant')::numeric > 0 and (linea->>'precio')::numeric >= 0
  end
$$;

-- Todas las líneas válidas y al menos una.
create or replace function public.cf_items_validos(datos jsonb)
returns boolean language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(datos) = 'array' and jsonb_array_length(datos) > 0 then
    not exists (select 1 from jsonb_array_elements(datos) as x(linea) where not public.cf_linea_valida(linea))
  else false end
$$;

-- Suma de cantidad × precio de las líneas válidas.
create or replace function public.cf_items_total(datos jsonb)
returns numeric language sql immutable set search_path = '' as $$
  select coalesce(sum((l->>'cant')::numeric * (l->>'precio')::numeric), 0)
  from jsonb_array_elements(case when jsonb_typeof(datos) = 'array' then datos else '[]'::jsonb end) as x(l)
  where public.cf_linea_valida(l)
$$;

-- Validación de partidas y total con trigger (no con CHECK), para revisar solo cuando
-- la venta es nueva o cambian sus partidas o su total. Así una venta antigua con formato
-- viejo se puede seguir marcando como borrada sin reescribirla.
alter table public.ventas drop constraint if exists cf_items_formato;
alter table public.ventas drop constraint if exists cf_total_cuadra;
create or replace function public.cf_validar_venta()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.items is distinct from old.items or new.total is distinct from old.total then
    if not public.cf_items_validos(new.items) then
      raise exception 'Venta % con partidas inválidas', new.id using errcode = '23514';
    end if;
    -- Hoy la app no maneja descuentos ni impuestos: el total debe ser la suma de las partidas.
    if abs(new.total - public.cf_items_total(new.items)) >= 0.01 then
      raise exception 'Venta %: el total % no coincide con las partidas %', new.id, new.total,
        public.cf_items_total(new.items) using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists cf_validar_venta on public.ventas;
create trigger cf_validar_venta before insert or update on public.ventas
  for each row execute function public.cf_validar_venta();
alter table public.ventas drop constraint if exists cf_montos_ventas;
alter table public.ventas add constraint cf_montos_ventas check (total > 0 and pago >= 0) not valid;
alter table public.gastos drop constraint if exists cf_monto_gasto;
alter table public.gastos add constraint cf_monto_gasto check (monto > 0) not valid;
alter table public.cortes drop constraint if exists cf_montos_corte;
alter table public.cortes add constraint cf_montos_corte
  check (fondo >= 0 and contado >= 0 and jsonb_typeof(conteo) = 'object') not valid;

-- ---------- Perfil automático al registrarse ----------
-- v2: solo cuenta como aceptado si acepto_aviso es exactamente el booleano true
--     (no basta con que el campo exista; false, "true" en texto o ausente = no aceptó).
create or replace function public.crear_perfil()
returns trigger language plpgsql security definer set search_path = '' as $$
declare acepto boolean := (new.raw_user_meta_data->'acepto_aviso') = 'true'::jsonb;
begin
  insert into public.perfiles (user_id, negocio, acepto_aviso, aviso_version)
  values (
    new.id,
    left(coalesce(new.raw_user_meta_data->>'negocio', ''), 120),
    case when acepto then now() end,
    case when acepto then left(new.raw_user_meta_data->>'aviso_version', 40) end
  )
  on conflict (user_id) do nothing;
  return new;
end $$;

drop trigger if exists al_registrarse on auth.users;
create trigger al_registrarse after insert on auth.users
  for each row execute function public.crear_perfil();

-- Perfiles faltantes (usuarios creados antes del trigger): se crean SIN fecha de aceptación
-- (no se inventa) y activos=false hasta que el administrador lo revise.
insert into public.perfiles (user_id, activo)
select u.id, false from auth.users u
where not exists (select 1 from public.perfiles p where p.user_id = u.id);

-- Corrección de la v1: aceptaba el aviso con solo existir el campo (aunque fuera false).
-- Se quita la aceptación a quien no mandó exactamente true. No se inventan fechas.
update public.perfiles p set acepto_aviso = null, aviso_version = null
from auth.users u
where u.id = p.user_id and p.acepto_aviso is not null
  and (u.raw_user_meta_data->'acepto_aviso') is distinct from 'true'::jsonb;

-- ¿La cuenta del usuario actual está activa?
create or replace function public.cuenta_activa()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select p.activo from public.perfiles p where p.user_id = auth.uid()), false)
$$;

-- ---------- Seguridad: cada negocio solo ve y escribe lo suyo ----------
alter table public.perfiles enable row level security;
alter table public.ventas   enable row level security;
alter table public.gastos   enable row level security;
alter table public.cortes   enable row level security;

-- v2: se parte de cero en permisos (también quita los heredados de "public") y se otorga lo mínimo.
revoke all on public.perfiles, public.ventas, public.gastos, public.cortes from public, anon, authenticated;
revoke all on function public.crear_perfil() from public, anon, authenticated;
revoke all on function public.cf_validar_venta() from public, anon, authenticated;
revoke all on function public.cuenta_activa() from public, anon, authenticated;
revoke all on function public.cf_linea_valida(jsonb), public.cf_items_validos(jsonb), public.cf_items_total(jsonb)
  from public, anon;
grant execute on function public.cuenta_activa() to authenticated;
grant execute on function public.cf_linea_valida(jsonb), public.cf_items_validos(jsonb), public.cf_items_total(jsonb)
  to authenticated;

-- Perfil: puede leerlo; solo puede cambiar nombre del negocio y productos (nunca "activo" ni fechas).
grant select on public.perfiles to authenticated;
grant update (negocio, productos, actualizado) on public.perfiles to authenticated;
-- Ventas, gastos y cortes: leer, crear y modificar lo propio. Nadie borra desde la app.
grant select, insert, update on public.ventas, public.gastos, public.cortes to authenticated;

drop policy if exists "perfil propio leer"   on public.perfiles;
drop policy if exists "perfil propio editar" on public.perfiles;
create policy "perfil propio leer" on public.perfiles for select to authenticated
  using (user_id = (select auth.uid()));
-- v2: una cuenta suspendida conserva la lectura pero no puede editar su perfil.
create policy "perfil propio editar" on public.perfiles for update to authenticated
  using (user_id = (select auth.uid()) and activo)
  with check (user_id = (select auth.uid()) and activo);

do $$
declare t text;
begin
  foreach t in array array['ventas','gastos','cortes'] loop
    execute format('drop policy if exists "propio leer" on public.%I', t);
    execute format('drop policy if exists "propio crear" on public.%I', t);
    execute format('drop policy if exists "propio editar" on public.%I', t);
    execute format('create policy "propio leer" on public.%I for select to authenticated
      using (user_id = (select auth.uid()))', t);
    execute format('create policy "propio crear" on public.%I for insert to authenticated
      with check (user_id = (select auth.uid()) and (select public.cuenta_activa()))', t);
    execute format('create policy "propio editar" on public.%I for update to authenticated
      using (user_id = (select auth.uid()))
      with check (user_id = (select auth.uid()) and (select public.cuenta_activa()))', t);
  end loop;
end $$;

-- ---------- Vistas para análisis ----------
-- security_invoker: desde la app cada negocio solo ve lo suyo;
-- el administrador, desde el panel de Supabase, ve a todos.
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

-- v2: ignora líneas con formato inválido en lugar de romper el reporte; incluye el id del producto.
create or replace view public.productos_vendidos with (security_invoker = true) as
select v.user_id, p.negocio, v.fecha,
       l->>'nombre'                                     as producto,
       (l->>'cant')::numeric                            as cantidad,
       (l->>'cant')::numeric * (l->>'precio')::numeric  as importe,
       l->>'id'                                         as producto_id  -- al final: compatible con la v1
from public.ventas v
join public.perfiles p on p.user_id = v.user_id
cross join lateral jsonb_array_elements(
  case when jsonb_typeof(v.items) = 'array' then v.items else '[]'::jsonb end) as x(l)
where not v.borrado and public.cf_linea_valida(l);

revoke all on public.resumen_diario, public.productos_vendidos from public, anon, authenticated;
grant select on public.resumen_diario, public.productos_vendidos to authenticated;

commit;
