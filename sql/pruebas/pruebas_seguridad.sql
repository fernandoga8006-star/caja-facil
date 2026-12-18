\set ON_ERROR_STOP 0
\set A '''aaaaaaaa-0000-0000-0000-000000000001'''
\set B '''bbbbbbbb-0000-0000-0000-000000000002'''
\echo '== Altas: true, false, texto "true", ausente =='
insert into auth.users values
 ('aaaaaaaa-0000-0000-0000-000000000001','{"negocio":"Aguas Ficticias A","acepto_aviso":true,"aviso_version":"2026-12-v1"}'),
 ('bbbbbbbb-0000-0000-0000-000000000002','{"negocio":"Tacos Ficticios B","acepto_aviso":true}'),
 ('cccccccc-0000-0000-0000-000000000003','{"negocio":"C false","acepto_aviso":false}'),
 ('dddddddd-0000-0000-0000-000000000004','{"negocio":"D texto","acepto_aviso":"true"}'),
 ('eeeeeeee-0000-0000-0000-000000000005','{"negocio":"E ausente"}')
 on conflict do nothing;
select negocio, activo, acepto_aviso is not null as acepto, aviso_version from perfiles where negocio not like 'V1%' order by negocio;
\echo '== A registra datos válidos =='
set role authenticated; select set_config('request.jwt.claim.sub','aaaaaaaa-0000-0000-0000-000000000001',false);
insert into ventas(user_id,id,fecha,hora,total,pago,items) values
 (:A,1766100000000001,'2026-12-18','10:00',95,100,'[{"id":"agua","nombre":"Agua","cant":1,"precio":60},{"id":"fr","nombre":"Fresas","cant":1,"precio":35}]'),
 (:A,1766100000000002,'2026-12-18','10:05',30,0,'[{"id":"agua","nombre":"Agua","cant":1,"precio":30}]');
-- reintento sin conexión: mismo id otra vez = no duplica
insert into ventas(user_id,id,fecha,hora,total,pago,items) values (:A,1766100000000001,'2026-12-18','10:00',95,100,'[{"id":"agua","nombre":"Agua","cant":1,"precio":60},{"id":"fr","nombre":"Fresas","cant":1,"precio":35}]')
 on conflict (user_id,id) do update set borrado=excluded.borrado;
update ventas set borrado=true where id=1766100000000002;
insert into gastos(user_id,id,tipo,fecha,monto,de_caja) values (:A,1,'gasto','2026-12-18',40,true),(:A,2,'gasto','2026-12-19',25,true),(:A,3,'inversion','2026-12-18',900,false);
insert into cortes(user_id,fecha,conteo,fondo,contado) values (:A,'2026-12-18','{"b200":1}',100,200);
update perfiles set negocio='Aguas Ficticias A2' where user_id=auth.uid();
\echo '== Resumen (venta borrada fuera, día 19 solo gastos, inversión fuera) =='
select fecha, ventas, num_ventas, gastos, utilidad from resumen_diario order by fecha;
select producto, cantidad, importe, producto_id from productos_vendidos;
\echo '== Ventas inválidas (todas deben fallar) =='
insert into ventas(user_id,id,fecha,total,items) values (:A,10,'2026-12-18',50,'[{"nombre":"X","cant":"1,5","precio":50}]');
insert into ventas(user_id,id,fecha,total,items) values (:A,11,'2026-12-18',50,'[{"nombre":"","cant":1,"precio":50}]');
insert into ventas(user_id,id,fecha,total,items) values (:A,12,'2026-12-18',50,'[]');
insert into ventas(user_id,id,fecha,total,items) values (:A,13,'2026-12-18',999,'[{"nombre":"X","cant":1,"precio":50}]');
insert into ventas(user_id,id,fecha,total,items) values (:A,14,'2026-12-18',-50,'[{"nombre":"X","cant":-1,"precio":50}]');
insert into gastos(user_id,id,tipo,fecha,monto) values (:A,20,'gasto','2026-12-18',0);
\echo '== Ataques de A (todos deben fallar) =='
insert into ventas(user_id,id,fecha,total,items) values (:B,30,'2026-12-18',10,'[{"nombre":"X","cant":1,"precio":10}]');
update perfiles set activo=true where user_id=auth.uid();
update perfiles set acepto_aviso=now() where user_id=auth.uid();
delete from ventas;
delete from perfiles;
reset role;
\echo '== B no ve nada de A (tablas y vistas) =='
set role authenticated; select set_config('request.jwt.claim.sub','bbbbbbbb-0000-0000-0000-000000000002',false);
select (select count(*) from ventas) ventas, (select count(*) from gastos) gastos, (select count(*) from cortes) cortes, (select count(*) from perfiles) perfiles, (select count(*) from resumen_diario) resumen, (select count(*) from productos_vendidos) prods;
update ventas set total=1;
reset role;
\echo '== Anónimo (todo debe fallar) =='
set role anon; select count(*) from ventas; select count(*) from perfiles; select count(*) from resumen_diario; select public.cuenta_activa(); reset role;
\echo '== Suspensión de A: lee sí; escribir y editar perfil no =='
update perfiles set activo=false where user_id=:A;
set role authenticated; select set_config('request.jwt.claim.sub','aaaaaaaa-0000-0000-0000-000000000001',false);
select count(*) as a_suspendido_lee_ventas from ventas;
insert into ventas(user_id,id,fecha,total,items) values (:A,40,'2026-12-18',10,'[{"nombre":"X","cant":1,"precio":10}]');
update perfiles set negocio='hack' returning 'EDITO (MAL)';
reset role; update perfiles set activo=true where user_id=:A;
\echo '== Borrar al usuario A en Auth (debe fallar: se conserva el historial) =='
delete from auth.users where id=:A;
select (select count(*) from ventas where user_id=:A) ventas_a, (select count(*) from gastos where user_id=:A) gastos_a;
