-- =========================================================
-- Caja Fácil · diagnóstico de SOLO LECTURA (propuesto por la revisión de ChatGPT)
-- Ejecutar ANTES de instalar o actualizar, solo si ya existen las tablas.
-- No modifica nada.
-- =========================================================
-- 1) Políticas actuales
select schemaname, tablename, policyname, roles, cmd, qual, with_check
from pg_policies where schemaname = 'public' and tablename in ('perfiles','ventas','gastos','cortes');

-- 2) Usuarios sin perfil
select u.id as sin_perfil from auth.users u
left join public.perfiles p on u.id = p.user_id where p.user_id is null;

-- 3) Aceptaciones del aviso que no vienen de un true exacto (error de la v1)
select p.user_id, p.acepto_aviso from public.perfiles p join auth.users u on u.id = p.user_id
where p.acepto_aviso is not null and (u.raw_user_meta_data->'acepto_aviso') is distinct from 'true'::jsonb;

-- 4) Ventas con partidas de formato inválido (incluye borradas)
select user_id, id, fecha, borrado from public.ventas
where case when jsonb_typeof(items) = 'array' then exists (
  select 1 from jsonb_array_elements(items) as x(linea)
  where not coalesce(jsonb_typeof(linea) = 'object'
    and jsonb_typeof(linea->'nombre') = 'string' and btrim(linea->>'nombre') <> ''
    and jsonb_typeof(linea->'cant') = 'number' and jsonb_typeof(linea->'precio') = 'number', false)
) else true end;
