# Pruebas locales de la base de datos

Se corren en un PostgreSQL local (no en Supabase), con datos ficticios:

```bash
createdb prueba
psql -d prueba -f sql/pruebas/simular_supabase.sql   # roles anon/authenticated y auth.users como en Supabase
psql -d prueba -f sql/01_esquema.sql                 # instalar (se puede correr dos veces)
psql -d prueba -f sql/pruebas/pruebas_seguridad.sql  # altas, aislamiento, anónimo, suspensión, inválidas, borrado
```

Resultado esperado: cada bloque marcado "deben fallar" muestra ERROR; los demás muestran datos.
