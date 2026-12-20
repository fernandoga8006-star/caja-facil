-- Caja Fácil · fiado (ventas a crédito).
-- La venta cuenta el día que se fió; el dinero entra a la caja el día que se paga.
begin;
alter table public.ventas add column if not exists fiado      text;        -- apodo, nombre o negocio de quien debe (null = se pagó al momento)
alter table public.ventas add column if not exists pagado     timestamptz; -- cuándo pagó el fiado
alter table public.ventas add column if not exists pagado_dia date;        -- día de negocio en que entró el dinero a la caja
alter table public.ventas drop constraint if exists cf_fiado;
alter table public.ventas add constraint cf_fiado check (
  (fiado is null and pagado is null and pagado_dia is null)
  or (fiado is not null and char_length(btrim(fiado)) between 1 and 60 and (pagado is null) = (pagado_dia is null))
);
create index if not exists cf_ventas_fiado on public.ventas (user_id) where fiado is not null and pagado is null and not borrado;
commit;
