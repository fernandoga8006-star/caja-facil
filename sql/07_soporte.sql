-- Caja Fácil · modo soporte.
-- El administrador puede operar el negocio de un cliente como si fuera suyo (cuando el cliente
-- pide ayuda). Cada cambio queda en la bitácora con el valor de antes y de después, y se puede
-- deshacer. Nunca se usa la llave service_role en el navegador: todo pasa por RLS y es_admin().
begin;

-- 1) Permisos de escritura para administradores (se suman a los del dueño).
do $$
declare t text;
begin
  foreach t in array array['ventas','gastos','cortes'] loop
    execute format('drop policy if exists "admin crear" on public.%I', t);
    execute format('drop policy if exists "admin editar" on public.%I', t);
    execute format('create policy "admin crear" on public.%I for insert to authenticated
      with check ((select public.es_admin()))', t);
    execute format('create policy "admin editar" on public.%I for update to authenticated
      using ((select public.es_admin())) with check ((select public.es_admin()))', t);
  end loop;
end $$;
drop policy if exists "admin editar" on public.perfiles;
create policy "admin editar" on public.perfiles for update to authenticated
  using ((select public.es_admin())) with check ((select public.es_admin()));

-- 2) Bitácora automática de lo que cambia un administrador en un negocio ajeno.
create or replace function public.cf_bitacora_soporte()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and new.user_id is distinct from auth.uid() and public.es_admin() then
    insert into public.bitacora (admin_id, user_id, accion, detalle)
    values (auth.uid(), new.user_id, 'soporte:' || tg_table_name || ':' || lower(tg_op),
      jsonb_build_object('antes', case when tg_op = 'UPDATE' then to_jsonb(old) end, 'despues', to_jsonb(new)));
  end if;
  return new;
end $$;
revoke all on function public.cf_bitacora_soporte() from public, anon, authenticated;
do $$
declare t text;
begin
  foreach t in array array['perfiles','ventas','gastos','cortes'] loop
    execute format('drop trigger if exists cf_bitacora_soporte on public.%I', t);
    execute format('create trigger cf_bitacora_soporte after insert or update on public.%I
      for each row execute function public.cf_bitacora_soporte()', t);
  end loop;
end $$;

-- 3) Deshacer un cambio hecho en modo soporte.
create or replace function public.admin_deshacer(p_id bigint)
returns text language plpgsql security definer set search_path = '' as $$
declare b public.bitacora; t text; op text; a jsonb; d jsonb;
begin
  if not public.es_admin() then raise exception 'Solo administradores' using errcode = '42501'; end if;
  select * into b from public.bitacora where id = p_id and accion like 'soporte:%';
  if not found then raise exception 'Cambio no encontrado'; end if;
  if coalesce(b.detalle->>'deshecho','') <> '' then return 'ya estaba deshecho'; end if;
  t := split_part(b.accion, ':', 2); op := split_part(b.accion, ':', 3);
  a := b.detalle->'antes'; d := b.detalle->'despues';
  if op = 'update' then
    if t = 'ventas' then
      update public.ventas x set fecha = r.fecha, hora = r.hora, total = r.total, pago = r.pago, items = r.items,
        borrado = r.borrado, fiado = r.fiado, pagado = r.pagado, pagado_dia = r.pagado_dia
      from jsonb_populate_record(null::public.ventas, a) r where x.user_id = r.user_id and x.id = r.id;
    elsif t = 'gastos' then
      update public.gastos x set tipo = r.tipo, fecha = r.fecha, categoria = r.categoria, descripcion = r.descripcion,
        monto = r.monto, de_caja = r.de_caja, borrado = r.borrado
      from jsonb_populate_record(null::public.gastos, a) r where x.user_id = r.user_id and x.id = r.id;
    elsif t = 'cortes' then
      update public.cortes x set conteo = r.conteo, fondo = r.fondo, contado = r.contado, guardado = r.guardado,
        abre = r.abre, cierra = r.cierra, actualizado = now()
      from jsonb_populate_record(null::public.cortes, a) r where x.user_id = r.user_id and x.fecha = r.fecha;
    elsif t = 'perfiles' then
      update public.perfiles x set negocio = r.negocio, productos = r.productos, hora_cierre = r.hora_cierre,
        inicio_fecha = r.inicio_fecha, inicio_monto = r.inicio_monto, actualizado = now()
      from jsonb_populate_record(null::public.perfiles, a) r where x.user_id = r.user_id;
    end if;
  elsif op = 'insert' then
    if t = 'ventas' then
      update public.ventas set borrado = true where user_id = (d->>'user_id')::uuid and id = (d->>'id')::bigint;
    elsif t = 'gastos' then
      update public.gastos set borrado = true where user_id = (d->>'user_id')::uuid and id = (d->>'id')::bigint;
    elsif t = 'cortes' then
      delete from public.cortes where user_id = (d->>'user_id')::uuid and fecha = (d->>'fecha')::date;
    end if;
  end if;
  update public.bitacora set detalle = detalle || jsonb_build_object('deshecho', now()) where id = p_id;
  return 'deshecho';
end $$;
revoke all on function public.admin_deshacer(bigint) from public, anon;
grant execute on function public.admin_deshacer(bigint) to authenticated;

commit;
