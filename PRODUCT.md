# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

## Users

- **Quien decide la compra:** el dueño o la dueña de una distribuidora pyme chilena. Evalúa Ruta en el sitio y en la demo, y paga el plan.
- **Quienes lo usan a diario:** el equipo de la distribuidora:
  - vendedores que toman pedidos y cobran;
  - bodegueros que reciben, cuentan y despachan, muchas veces desde el celular dentro de la bodega;
  - administrativos que facturan, cobran y llevan las finanzas.
- Los roles de la app (administrador, ventas y otros) restringen lo que cada persona puede hacer.

## Product Purpose

Ruta ordena el stock, las compras, los pedidos, los despachos, la facturación y la cobranza de una distribuidora pyme en un solo lugar. Reemplaza las planillas, los cuadernos y los mensajes de WhatsApp.

El éxito es que el stock del sistema cuadre con lo que hay en la bodega, que nadie prometa mercadería que no existe, y que el dueño sepa quién le debe y desde cuándo.

## Positioning

- **El stock sale solo de movimientos.** Cada entrada, salida y ajuste queda con responsable y fecha, y el pedido reserva la mercadería al guardarse.
- **Se entiende el primer día.** Usa el lenguaje de la bodega (fardos, guía, por despachar) y una cola de tareas, "Qué hacer ahora", en lugar de módulos contables.
- **El celular sirve en la bodega.** Desde el teléfono se escanea con la cámara o con lector, se despacha y se registra el reparto con la firma de quien recibe.
- **Precio pyme.** Los planes están en pesos con IVA, la prueba dura 14 días sin tarjeta y los datos se cargan desde Excel.

## Operating Context

- Rubros: distribuidoras de abarrotes, bebidas, limpieza y consumo masivo, con bodega propia y reparto.
- Documentos y conceptos chilenos de uso diario: factura, guía de despacho, nota de crédito, RUT, giro, comuna, CAF y folios, AFP, imposiciones, UF y UTM.
- Se usa en el computador (administración) y en el celular (bodega, reparto y ventas en terreno).
- Es una PWA: un `app.html` de un solo archivo, la landing en `index.html`, Supabase como backend y despliegue en Vercel.
- La demo pública abre con datos de ejemplo.

## Capabilities and Constraints

- **Facturación electrónica (estado confirmado al 2026-12-08): en certificación ante el SII.**
  - Ruta genera, timbra y firma los DTE, pero todavía no los envía al SII.
  - Hoy los documentos salen en PDF.
  - Toda pantalla y todo texto del sitio deben decir esto mismo. Ninguno puede afirmar que Ruta ya emite al SII.
- Emitir un documento tributario es irreversible: solo se corrige con una nota de crédito. Las acciones irreversibles piden confirmación con las consecuencias concretas.
- Hay módulos de plan superior (Remuneraciones, Contabilidad) en el plan Corporativo. Remuneraciones está "en prueba".
- **Códigos SAP:** se decidió que se muestren solo si el usuario lo activa en ajustes ("Vengo de SAP"). Los códigos siguen disponibles como atajo del buscador.

## Brand Commitments

- Nombre: Ruta.
- La identidad visual vigente está en `index.html` y `app.html`, y la propuesta de rediseño en `docs/rediseno/`.
- Voz: español de Chile, simple y concreto. Se tutea al usuario y se nombran las consecuencias ("Lo reservado queda libre para otros pedidos").

## Evidence on Hand

- La demo con datos de ejemplo es la única evidencia del producto que se puede mostrar hoy.
- **Todavía no existen** (no se deben inventar ni insinuar):
  - clientes ni pilotos citables;
  - testimonios;
  - logos de clientes;
  - cifras de uso;
  - correo con dominio propio;
  - razón social ni RUT de empresa para mostrar.
- El contacto actual es un correo personal. Reemplazarlo es una decisión pendiente del dueño.

## Product Principles

1. **El stock no se edita: se mueve.** Toda cifra se puede explicar con los movimientos que la forman.
2. **Primero lo que hay que hacer.** La app muestra tareas con su verbo antes que menús y reportes.
3. **Lo irreversible se protege más que lo reversible.** Facturar, pagar y cerrar un mes siempre se confirman, y nunca se disparan con un atajo de teclado.
4. **Una sola verdad.** El sitio, la app y los documentos dicen lo mismo sobre lo que Ruta hace hoy.
5. **El celular de bodega es un usuario de primera clase**, no una versión reducida del escritorio.
