-- Caja Fácil · día de trabajo (jornada): abrir y cerrar caja.
-- Un negocio que abre a las 6 pm y cierra a las 3 am cuenta todo para el día en que abrió.
begin;
alter table public.cortes add column if not exists abre   timestamptz;   -- cuándo se tocó "Abrir caja"
alter table public.cortes add column if not exists cierra timestamptz;   -- cuándo se tocó "Cerrar caja"
-- Si se olvida abrir caja: lo vendido antes de esta hora cuenta para el día anterior (0 a 12).
alter table public.perfiles add column if not exists hora_cierre smallint not null default 8;
alter table public.perfiles drop constraint if exists cf_hora_cierre;
alter table public.perfiles add constraint cf_hora_cierre check (hora_cierre between 0 and 12);
grant update (hora_cierre) on public.perfiles to authenticated;
commit;
