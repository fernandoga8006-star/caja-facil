\set ON_ERROR_STOP 0
insert into public.admin_codigo(huella) values (encode(sha256(convert_to('CODIGO-1','UTF8')),'hex')) on conflict (id) do update set huella=excluded.huella;
insert into auth.users(id,email,raw_user_meta_data) values
 ('11111111-1111-1111-1111-111111111111','jefe@x.mx','{"negocio":"Ponche","acepto_aviso":true,"aviso_version":"v1"}'),
 ('22222222-2222-2222-2222-222222222222','b@x.mx','{"negocio":"Tacos","acepto_aviso":true}'),
 ('33333333-3333-3333-3333-333333333333','c@x.mx','{"negocio":"Tortas"}') on conflict do nothing;
set role authenticated;
-- B intenta datos
set request.jwt.claim.sub='22222222-2222-2222-2222-222222222222';
insert into ventas(user_id,id,fecha,total,pago,items) values (auth.uid(),1,'2026-12-19',60,100,'[{"id":"t","nombre":"Taco","cant":3,"precio":20}]');
select 'B es_admin', es_admin();
select 'B lista (debe fallar)'; select * from admin_negocios('2026-12-19');
select 'B estado (debe fallar)'; select admin_estado('33333333-3333-3333-3333-333333333333',false);
select 'B codigo malo (debe fallar)'; select reclamar_admin('MALO');
select 'B lee bitacora (0)', count(*) from bitacora;
select 'B lee tablas admin (debe fallar)'; select * from administradores;
select 'B ve ventas ajenas (solo 1 propia)', count(*) from ventas;
-- Jefe reclama
set request.jwt.claim.sub='11111111-1111-1111-1111-111111111111';
select 'jefe reclama', reclamar_admin('CODIGO-1');
select 'jefe es_admin', es_admin();
set request.jwt.claim.sub='33333333-3333-3333-3333-333333333333';
select 'C reclama con mismo codigo (debe fallar)'; select reclamar_admin('CODIGO-1');
set request.jwt.claim.sub='11111111-1111-1111-1111-111111111111';
select negocio,correo,activo,es_admin,ventas_hoy,num_hoy,ventas_mes,num_total from admin_negocios('2026-12-19');
select 'jefe ve ventas de todos', count(*) from ventas;
select 'jefe ve resumen', negocio, ventas from resumen_diario;
select 'jefe intenta escribir venta ajena (debe fallar)'; update ventas set total=1 where user_id='22222222-2222-2222-2222-222222222222';
select 'filas cambiadas arriba deben ser 0';
select 'jefe intenta insertar como B (debe fallar)'; insert into ventas(user_id,id,fecha,total,pago,items) values ('22222222-2222-2222-2222-222222222222',2,'2026-12-19',20,0,'[{"id":"t","nombre":"Taco","cant":1,"precio":20}]');
select 'jefe se suspende (debe fallar)'; select admin_estado('11111111-1111-1111-1111-111111111111',false);
select admin_estado('22222222-2222-2222-2222-222222222222',false,'no pagó');
select 'bitacora', accion, detalle from bitacora order by id;
set request.jwt.claim.sub='22222222-2222-2222-2222-222222222222';
select 'B suspendido inserta (debe fallar)'; insert into ventas(user_id,id,fecha,total,pago,items) values (auth.uid(),3,'2026-12-19',20,0,'[{"id":"t","nombre":"Taco","cant":1,"precio":20}]');
select 'B lee su perfil', activo from perfiles;
set request.jwt.claim.sub='11111111-1111-1111-1111-111111111111';
select admin_estado('22222222-2222-2222-2222-222222222222',true);
set request.jwt.claim.sub='22222222-2222-2222-2222-222222222222';
insert into ventas(user_id,id,fecha,total,pago,items) values (auth.uid(),3,'2026-12-19',20,0,'[{"id":"t","nombre":"Taco","cant":1,"precio":20}]');
select 'B reactivado ventas', count(*) from ventas;
reset role;
set role anon;
select 'anon es_admin (debe fallar)'; select es_admin();
select 'anon lista (debe fallar)'; select * from admin_negocios(current_date);
reset role;
