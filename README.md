# Caja Fácil

Punto de venta sencillo para locatarios y pequeños negocios, pensado para el celular.

- **Ventas:** pedido, total y cálculo de cambio.
- **Gastos:** gastos del día e inversión inicial.
- **Productos:** nombre del negocio, productos y precios, pasar datos de otra app.
- **Corte de caja:** conteo de billetes y monedas por día y entrega de cuentas.
- **Tablero:** ventas, gastos, utilidad, lo más vendido y recuperación de la inversión.

## Cómo funciona

- `index.html` — la app del locatario. Cada negocio crea su cuenta (correo y contraseña).
  Todo se guarda en el celular y se sube a la nube (Supabase); sin internet sigue
  funcionando y sube después. En otro celular, entrando con la misma cuenta, aparece todo.
- `admin.html` — Panel C.E.O_DATA: todos los negocios, ventas, detalle por negocio,
  suspender / reactivar (con bitácora) y exportar a CSV. Solo para administradores.
- `aviso.html` — aviso de privacidad.
- `manifest.json`, `sw.js`, `img/` — para instalarla como app en el celular.
- `sql/01_esquema.sql`, `sql/02_admin.sql` — base de datos y seguridad (RLS por negocio).

La clave que aparece en el código es la *publishable key* de Supabase: es pública por diseño
y la seguridad la dan las políticas RLS. Nunca se usa la llave `service_role` en el navegador.

## Publicación

GitHub Pages desde la rama `main` (carpeta raíz):
https://fernandoga8006-star.github.io/caja-facil/
