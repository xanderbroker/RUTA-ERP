# Cómo se publica un cambio

1. Al subir un cambio a `main`, GitHub corre todas las pruebas (`.github/workflows/pruebas.yml`, cerca de 1 minuto).
2. Vercel prepara la versión nueva y espera el control **Listo para publicar**, que solo queda en verde si todo pasa.
3. En verde, el sitio cambia solo. En rojo, el sitio sigue con la versión anterior y GitHub avisa por correo.

Para arreglar una falla basta con subir otro cambio que pase las pruebas.

- El control se elige en Vercel: Settings → Deployment Checks. Si se le cambia el nombre en `pruebas.yml`, hay que elegirlo de nuevo.
- En una emergencia, Vercel permite publicar igual con **Force Promote**.
- Correr las pruebas en un computador: `tests/navegador.sh` (la app), `tests/base.sh` (reglas de la base) y `tests/respaldo.sh` (respaldo).

Comprobado el 31 de diciembre de 2026: un cambio con una falla a propósito no llegó al sitio.
