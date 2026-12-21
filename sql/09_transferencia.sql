-- 09: Cobro por transferencia (QR con los datos de la cuenta + foto del comprobante)
-- Se puede correr dos veces sin romper nada.

-- Datos bancarios del negocio: {banco, titular, clabe, tarjeta, cuenta}
alter table public.perfiles add column if not exists transferencia jsonb;
grant update (transferencia) on public.perfiles to authenticated;

-- Ventas pagadas por transferencia: no entran al efectivo de la caja.
alter table public.ventas add column if not exists transferencia boolean not null default false;
alter table public.ventas add column if not exists confirmada timestamptz;   -- cuándo se vio que "ya cayó"
alter table public.ventas add column if not exists comprobante text;         -- ruta de la foto en Storage

-- Una venta no puede ser fiado y transferencia a la vez; solo una transferencia se confirma.
alter table public.ventas drop constraint if exists cf_transferencia;
alter table public.ventas add constraint cf_transferencia
  check ((not transferencia and confirmada is null) or (transferencia and fiado is null)) not valid;

-- Fotos de comprobantes: carpeta privada por negocio  comprobantes/<user_id>/<id_venta>.jpg
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('comprobantes', 'comprobantes', false, 1048576, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 1048576,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "comprobantes ver"    on storage.objects;
drop policy if exists "comprobantes subir"  on storage.objects;
drop policy if exists "comprobantes cambiar" on storage.objects;

-- El dueño ve, sube y reemplaza solo en su carpeta; el administrador (soporte) en cualquiera.
create policy "comprobantes ver" on storage.objects for select to authenticated
  using (bucket_id = 'comprobantes' and ((storage.foldername(name))[1] = auth.uid()::text or public.es_admin()));
create policy "comprobantes subir" on storage.objects for insert to authenticated
  with check (bucket_id = 'comprobantes' and ((storage.foldername(name))[1] = auth.uid()::text or public.es_admin()));
create policy "comprobantes cambiar" on storage.objects for update to authenticated
  using (bucket_id = 'comprobantes' and ((storage.foldername(name))[1] = auth.uid()::text or public.es_admin()));

-- Solo el administrador (soporte) puede borrar un comprobante, por ejemplo una foto equivocada.
drop policy if exists "comprobantes borrar" on storage.objects;
create policy "comprobantes borrar" on storage.objects for delete to authenticated
  using (bucket_id = 'comprobantes' and public.es_admin());
