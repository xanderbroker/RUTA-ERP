# Propuesta: cobro automático

**Estado:** propuesta, sin implementar. Hace falta que decidas lo de la sección «Lo que necesito de ti».

## Cómo se cobra hoy

1. La empresa pide un plan desde *Planes* y queda una solicitud en la tabla `solicitudes`.
2. Ve las instrucciones de transferencia, que escribes en *Administración de Ruta*.
3. Transfiere y te manda el comprobante.
4. Tú revisas el pago y activas el plan por N meses en *Administración de Ruta*, que llama a la función `fijar_plan`.

Para un piloto con pocos clientes esto funciona. A partir de unos 10 o 20 clientes, revisar pagos y activar planes a mano se vuelve trabajo diario y es fácil equivocarse.

## Propuesta

Que la empresa pague con tarjeta o transferencia desde Ruta y que el plan se active solo.

1. En *Planes*, el botón «Pagar» llama a una nueva función de servidor (`pagar`). Esta crea el cobro en el proveedor de pagos con el monto del plan y la empresa, y devuelve un enlace de pago.
2. La persona paga en la página del proveedor y vuelve a Ruta.
3. El proveedor avisa a otra función (`pago-aviso`, el «webhook»). Esa función:
   - verifica la firma del aviso, para que nadie pueda activar un plan con un aviso falso;
   - consulta el pago al proveedor para confirmar que está pagado y que el monto coincide;
   - activa el plan con la misma lógica de `fijar_plan`, sin depender de tu sesión;
   - guarda el pago en una tabla nueva `pagos`, sin repetir pagos ya procesados.
4. *Administración de Ruta* muestra los pagos recibidos. La activación manual se mantiene para transferencias y casos especiales.

Lo que no cambia: los precios de los planes, el período de prueba y la regla de que, con el plan vencido, los datos se pueden ver pero no guardar.

## Proveedores posibles en Chile

Todos permiten cobrar con tarjeta desde una página propia y avisar con webhook. Las comisiones, la forma de abono y los requisitos para abrir la cuenta cambian, así que hay que revisarlos en el sitio de cada uno antes de elegir.

- **Flow**: acepta varios medios de pago (Webpay, transferencia) y tiene suscripciones.
- **Mercado Pago**: tiene suscripciones con cobro mensual automático.
- **Khipu**: pagos por transferencia bancaria.
- **Transbank (Webpay Plus u Oneclick)**: tarjetas directo con Transbank. Requiere un proceso de afiliación.

Hay dos modelos posibles:

- **Cobro mensual automático (suscripción):** la tarjeta queda guardada en el proveedor y se cobra cada mes. Hay menos fricción y menos clientes que se olvidan de pagar.
- **Pago por período:** la empresa paga 1, 3, 6 o 12 meses cuando quiere. Se parece más a lo que existe hoy y es más simple de implementar.

## Lo que necesito de ti

1. Qué proveedor usar.
2. Qué modelo de cobro: suscripción o pago por período.
3. Una cuenta en ese proveedor a nombre de la empresa, primero en modo de pruebas.
4. Las llaves de la API del proveedor. Van como secretos de Supabase y nunca en el repositorio ni en el chat.
5. Cómo emitirás la boleta o factura por la suscripción. Mientras Ruta no esté certificado ante el SII, tiene que salir de tu sistema actual.

## Cambios que implica

- **Base de datos:** una tabla `pagos` y una función para activar el plan desde el servidor.
- **Supabase:** dos funciones de servidor nuevas, `pagar` y `pago-aviso`.
- **App:** botón de pago en *Planes* y lista de pagos en *Administración de Ruta*.
- **Pruebas:** con la cuenta de pruebas del proveedor (pago aprobado, rechazado y aviso repetido) antes de activar el cobro real.
