# Rediseño de Ruta · boceto

Propuesta visual para la app y el sitio. **Es un boceto: no cambia la app real** (`app.html`, `index.html`).

## Idea

Ruta se ve como los papeles con que trabaja una distribuidora: el recuadro rojo con RUT y folio de los documentos chilenos, números en letra de máquina alineados como en una planilla, fondo color papel y la línea naranja del logo uniendo las etapas por las que pasa cada caja (por recibir → en bodega → reservado → por despachar → por cobrar).

- Tipografías: Archivo (textos y títulos) e IBM Plex Mono (números, folios y códigos).
- Colores: papel `#F2EEE5`, tinta `#16181B`, línea de ruta `#E2672E`. Rojo `#A8231B` = problema, ámbar `#8A5300` = aviso, verde `#2D6A3E` = bien.
- Datos: los de la demo (productos, clientes, montos y el pedido 12324).

## Pantallas (se abren directo en el navegador)

| Archivo | Qué muestra |
|---|---|
| [`inicio.html`](inicio.html) | Inicio de la app: "La ruta de hoy" y la cola "Qué hacer ahora" |
| [`pedido.html`](pedido.html) | Detalle del pedido 12324 con su avance y lo que falta |
| [`celular-inventario.html`](celular-inventario.html) | Contar inventario en el celular (bodega) |
| [`sitio.html`](sitio.html) | Portada del sitio |

En la vista previa de Vercel: `/docs/rediseno/inicio`, `/docs/rediseno/pedido`, etc.

## Lienzo editable

La carpeta `lienzo/` tiene los archivos originales del lienzo de diseño (`.dc.html` y `canvas.json`). Solo se ven dentro de la herramienta de diseño en que se hicieron; las páginas de arriba se generaron a partir de ellos.

## Estado

- Revisado en navegador a 1440 px y 390 px: sin desbordes horizontales.
- En celular, el menú lateral se oculta pero el boceto no dibuja el botón para abrirlo (la app real sí lo tiene).
- Pendiente: decidir la dirección y luego aplicarla a `app.html` e `index.html` por partes.
