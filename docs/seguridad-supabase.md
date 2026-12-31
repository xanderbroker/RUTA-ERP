# Revisión de seguridad de Supabase

**Fecha:** 9 de diciembre de 2026
**Proyecto:** `ruta-erp` (`npqdbpltdwmtoojoomlx`), región `sa-east-1` (São Paulo)
**Método:** solo lectura. Se revisaron las políticas RLS, los permisos de cada función, el código de las funciones de servidor (`sii` e `invitar`) y los avisos de seguridad de Supabase. No se cambió nada en la base.

Al momento de la revisión, la base tenía 1 empresa y 1 usuario.

## Resultado

No se encontraron accesos de una empresa a los datos de otra. La aislación entre empresas está bien diseñada.

| Qué se revisó | Resultado |
|---|---|
| RLS en las tablas de `public` | Activado en las 13 tablas. |
| Lectura de datos | Solo miembros de la empresa (`privado.es_miembro`). Remuneraciones, solo administradores. |
| Escritura de datos | No hay políticas de INSERT/UPDATE sobre `datos`. Se escribe solo con `guardar_datos`, que exige ser miembro, que la empresa esté activa y que no se borren movimientos ni historial, y limita lo que cada rol puede cambiar. La contabilidad solo la crea y la cambia un administrador. |
| Funciones con permisos elevados (SECURITY DEFINER) que puede llamar un usuario | Las 21 validan quién llama antes de actuar. `fijar_plan`, `extender_prueba`, `fijar_ajuste`, `panel_empresas`, `panel_errores` y `error_resuelto` exigen ser dueño de Ruta. Todas fijan `search_path`. |
| Funciones sin validación propia (`usuario_por_correo`, `reservar_folio`, `reservar_folio_doc`, `folio_libre`, `aviso_llave`, `aviso_tomar`, `aviso_olvidar`) | Solo las puede ejecutar el servidor (`service_role`). Ni `anon` ni `authenticated` tienen permiso. |
| Esquema `privado` | `anon` no tiene acceso. |
| Función `invitar` | Exige sesión. La invitación se crea con los permisos de quien invita (la base exige que sea administrador). Límite: 20 por hora por empresa. CORS: solo el sitio. |
| Función `sii` | Exige sesión y ser miembro. Subir CAF y aceptar o reclamar documentos exige ser administrador. La llave del CAF nunca vuelve al navegador. Revisa que la empresa esté activa antes de timbrar. Solo timbra documentos ya guardados como borrador en la empresa, y cada documento usa un solo folio. |
| Confirmación de correo | Activada: el único usuario recibió el correo de confirmación. Esto es importante porque al entrar se aceptan las invitaciones pendientes para ese correo. |
| Verificación en dos pasos | Voluntaria, con una app de códigos. A quien la activó, la base de datos no le deja leer ni guardar nada hasta que escribe el código (`privado.sesion_ok`, en las 13 tablas y en las funciones). Tampoco puede cambiar su correo o contraseña sin el código. Una tabla nueva en `public` necesita su política «pide el segundo paso»: `tests/segundo-paso.sql` falla si falta. |
| Aviso de errores | Quien tiene cuenta solo puede anotar errores (`anotar_errores`), con topes por persona y en total. Verlos y resolverlos exige ser dueño de Ruta. Las tablas están en `privado`, sin acceso directo para nadie. El mensaje se limpia de textos, correos y números en la app y otra vez en la base. |
| Portal con enlace | Es lo único que funciona sin cuenta: `portal_ver` y `portal_pedir`, siempre con la clave del enlace (122 bits al azar, va después del `#` y no llega al servidor del sitio). Muestran solo el nombre del cliente, sus precios, si hay stock (sin cantidades) y sus pedidos; nunca costos, deudas, RUT ni otros clientes. El precio lo pone la base. Hay topes por enlace: 1.000 visitas y 20 pedidos al día, y 5 pedidos sin confirmar. Un pedido no toca el stock ni los datos de la empresa hasta que un administrador o vendedor lo confirma. Crear, ver y anular enlaces exige ese mismo rol; un enlace anulado deja de servir al instante, y también si el número de cliente pasa a ser otro, si el plan no incluye portal o si la cuenta venció. |
| Avisos al celular | Al entrar un pedido por enlace, la base llama a la función `avisar` solo con el número del pedido. La función no exige sesión porque no acepta textos ni destinatarios: los entrega la base, una sola vez por pedido, y no devuelve datos. Reciben el aviso solo administradores y vendedores de esa empresa con la sesión abierta. El contenido va cifrado para cada equipo. La llave que firma los avisos la crea la función y queda en `privado`, sin acceso directo para nadie. Solo se manda a los servicios de Apple, Google, Mozilla y Microsoft. Si el aviso falla, el pedido entra igual. |
| Archivos (Storage) | No hay buckets. |

## Avisos de Supabase

- **«Funciones SECURITY DEFINER que pueden ejecutar los usuarios».** Incluye las dos del portal, que se pueden llamar sin cuenta. Es intencional: así se escribe con validaciones. Cada función se revisó y valida al que llama. No requiere cambios.
- **«Protección de contraseñas filtradas desactivada».** Compara las contraseñas nuevas con bases de contraseñas filtradas. Se activa en *Authentication → Providers → Email*. En Supabase está disponible desde el plan Pro.
- **Índices sin uso (8, rendimiento).** Normal con una base casi vacía. No conviene borrarlos todavía.

## Lo que hay que hacer antes de tener clientes reales

1. **Pasar el proyecto al plan Pro** (la organización está en *Free*). En el plan gratuito, Supabase pausa los proyectos inactivos y no ofrece respaldos automáticos descargables ni recuperación a un punto en el tiempo. Para datos de clientes, ambas cosas importan. Revisa las condiciones vigentes en la página de precios de Supabase antes de decidir.
   *Mientras se siga en el plan gratis:* el workflow `respaldo.yml` hace un respaldo diario cifrado que se guarda 30 días, y mantiene el proyecto activo para que no se pause (ver [respaldos.md](respaldos.md)). La idea es pasar a Pro cuando entre el primer cliente que pague.
2. **Activar la protección de contraseñas filtradas** (punto anterior; requiere el plan Pro).
3. **No desactivar nunca la confirmación de correo.** Si se desactiva, alguien podría registrarse con el correo de una persona invitada y entrar a esa empresa.
4. **Dejar el esquema base en el repositorio.** `docs/migraciones` solo tiene los cambios posteriores (7 archivos con 3 de las 22 políticas). No está el esquema base: las tablas `empresas`, `miembros`, `datos` e `invitaciones`, sus políticas y funciones como `crear_empresa` e `iniciar_cuenta`. Conviene exportarlas para que la configuración pueda revisarse y reconstruirse. Se puede usar `supabase db dump --schema public,privado` o pedírmelo con acceso al proyecto.

## Riesgos menores (no bloquean el piloto)

- Cualquier usuario con sesión puede crear hasta 10 empresas, y cada una parte con su período de prueba. Si alguien abusa de esto, conviene limitarlo a 1 o 2.
- La función `invitar` le dice a quien invita si el correo ya tenía cuenta en Ruta (`correo: "existente"`). Solo lo ve un administrador, pero cualquiera puede crear una empresa y ser administrador. El impacto es bajo: revela si un correo usa Ruta.
- Todos los datos de una empresa se guardan en un solo documento (`datos.data`) con control de versión. Funciona bien para una pyme. Con muchas personas editando a la vez, aparecerán más avisos de «conflicto». Hay que observarlo en el piloto.

## Mora (pago atrasado)

Desde el 2026-12-09, `privado.empresa_activa` da **10 días de gracia** después de `pagado_hasta` (migración `docs/migraciones/2026-12-09-mora-10-dias.sql`). Pasado ese plazo, la cuenta queda en solo lectura. La función `sii` (timbrar) aplica la misma regla, y la app muestra un aviso a los usuarios de la empresa durante la gracia. La prueba gratis no tiene gracia.

## Por qué el inicio de sesión usa el flujo «implicit»

Las invitaciones se crean en el servidor (`inviteUserByEmail`), y Supabase no admite PKCE en ese caso: con `flowType: 'pkce'` la app rechaza
el enlace y la persona invitada no puede entrar. Para pasar a PKCE hay que cambiar antes las plantillas de correo de Supabase
(enlace con `token_hash`) y canjearlo en la app con `verifyOtp`.

## Si alguien pierde el celular de los dos pasos

1. Con la clave que guardó al activarlos, puede agregar la cuenta en la app de códigos de otro celular. No hay que hacer nada más.
2. Sin esa clave, hay que quitárselos en Supabase: *Authentication → Users →* la persona *→ quitar sus factores de MFA*. Después entra solo con su contraseña y puede activarlos de nuevo.

Antes de quitarlos, confirma por otro medio (una llamada, por ejemplo) que quien lo pide es de verdad esa persona: es justo lo que intentaría alguien que le robó la contraseña.

El respaldo diario no incluye los dos pasos. Si se restaura en un proyecto nuevo, cada persona entra con su contraseña y los vuelve a activar.
