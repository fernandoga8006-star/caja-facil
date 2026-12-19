-- Caja Fácil · inicio de caja.
-- La caja se va juntando día con día: lo que debe haber = dinero de inicio
-- + todas las ventas desde la fecha de inicio − gastos pagados con dinero de la caja.
begin;
alter table public.perfiles add column if not exists inicio_fecha date;                         -- desde qué día se cuenta la caja
alter table public.perfiles add column if not exists inicio_monto numeric(12,2) not null default 0; -- con cuánto dinero empezó
alter table public.perfiles drop constraint if exists cf_inicio_monto;
alter table public.perfiles add constraint cf_inicio_monto check (inicio_monto >= 0 and inicio_monto < 100000000);
grant update (inicio_fecha, inicio_monto) on public.perfiles to authenticated;
commit;
