# Checklist del piloto

El objetivo es que 1 a 3 distribuidoras usen Ruta en su trabajo diario durante 4 semanas, y saber con datos qué funciona, qué falla y si pagarían.

Úsalo como lista: marca cada punto cuando esté hecho.

## Antes de empezar (tú)

- [ ] Los PRs pendientes están mergeados y el sitio publicado.
- [ ] Supabase está en un plan con respaldos y sin pausa por inactividad (ver `docs/seguridad-supabase.md`).
- [ ] Los términos y la política de privacidad tienen razón social, RUT, domicilio, correos y plazos completos, sin el aviso de borrador.
- [ ] Las instrucciones de pago están cargadas en *Administración de Ruta → Instrucciones de pago*.
- [ ] Le dejaste claro a cada piloto que **Ruta todavía no emite documentos con validez ante el SII** y que sigue facturando con su sistema actual.
- [ ] Acordaste con cada piloto un contacto (WhatsApp) y un horario para resolver dudas.
- [ ] Definiste el precio que tendrá después del piloto. Si el piloto es gratis, que quede por escrito hasta qué fecha.

## Día 1 (con el cliente, idealmente en persona o en videollamada)

- [ ] El administrador crea su cuenta y confirma el correo.
- [ ] Completa los datos de la empresa en *Mi empresa* (razón social, RUT, dirección, logo).
- [ ] Crea las bodegas que usa de verdad.
- [ ] **Carga de datos** desde *Datos → Importar desde Excel*, en este orden:
  1. Proveedores
  2. Productos, con su stock inicial
  3. Clientes
- [ ] Compara el stock de 5 productos en Ruta con lo que hay físicamente en la bodega.
- [ ] Invita al equipo (bodega y ventas) con su rol correcto.
- [ ] Cada persona entra desde su celular y hace una acción real: un pedido, una recepción o un ajuste.
- [ ] Descarga un respaldo (*Respaldo de datos*) y guárdalo fuera de Ruta.

Anota cuánto tardó la carga de datos y dónde se trabaron: es la primera impresión del producto.

## Semana 1: uso diario

- [ ] Todas las entradas de mercadería se registran en Ruta (*Recibir mercadería*).
- [ ] Todos los pedidos se ingresan en Ruta.
- [ ] Los despachos se marcan cuando salen.
- [ ] Al final de la semana se cuentan 10 productos y se compara con Ruta. Anota las diferencias y su causa.
- [ ] Revisa *Movimientos* (y *Auditoría*, si su plan la incluye) para ver quién usó Ruta y cuánto.
- [ ] Llamada corta (15 minutos): qué fue fácil, qué fue lento, qué hicieron fuera de Ruta y por qué.

## Semanas 2 a 4

- [ ] Cobranza: registran los pagos de clientes en Ruta.
- [ ] Usan *Sugerencia de compra* u *Órdenes de compra* al menos una vez.
- [ ] Hacen un conteo de inventario completo de una bodega.
- [ ] Actualizan precios desde Excel al menos una vez, si cambian precios en ese período.
- [ ] Llamada semanal de 15 minutos, con notas.

## Qué medir

| Medida | Cómo se ve |
|---|---|
| Uso | Días de la semana con movimientos; personas distintas que registran algo (*Movimientos* o *Auditoría*). |
| Exactitud de stock | Diferencias en los conteos de 10 productos, semana 1 contra semana 4. |
| Tiempo | Cuánto demora ingresar un pedido o recibir una compra, comparado con cómo lo hacían antes. |
| Problemas | Lista de errores o trabas, con fecha y quién lo reportó. |
| Intención de pago | Al final: «¿Pagarías $X al mes por esto?» y por qué. |

## Cómo termina el piloto

Al final de la semana 4, decide con cada cliente una de tres cosas:

- **Sigue pagando:** activa su plan en *Administración de Ruta*.
- **Sigue con cambios:** anota qué tendría que cambiar y en qué plazo.
- **No sigue:** pregunta por qué y entrégale sus datos en Excel (*Respaldo de datos → Descargar todo en Excel*).

## Testimonios y números para la portada

En la portada **solo va lo que un cliente dijo o lo que se midió**. No se escribe un testimonio por el cliente ni se redondean números a favor.

Antes de publicar, pide autorización por escrito (un correo basta). Texto sugerido:

> Hola [nombre]: queremos publicar en ruta-erp.vercel.app este comentario tuyo:
> «[cita textual]»
> junto a tu nombre, cargo y el nombre de [empresa]. ¿Nos autorizas? Puedes pedirnos que lo quitemos cuando quieras.

Guarda la respuesta. Si el cliente prefiere no aparecer con su nombre, publica solo el rubro y la región («Distribuidora de abarrotes, Región Metropolitana»), siempre que lo autorice.

Números que sirven, siempre con su fuente:

- «Pasamos de X a Y diferencias de stock en el conteo de 10 productos», si lo mediste en semana 1 y semana 4.
- «Cargamos N productos en M minutos», si lo cronometraste el día 1.
