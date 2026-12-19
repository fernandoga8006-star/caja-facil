-- Caja Fácil · el corte de caja se guarda con botón ("Guardar corte").
-- guardado = cuándo se guardó el corte; null = conteo en borrador.
alter table public.cortes add column if not exists guardado timestamptz;
