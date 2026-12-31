# Respaldos de la base de datos

Ruta usa el plan gratis de Supabase. Ese plan no trae respaldos y pausa el proyecto si pasa una semana sin uso.
Para cubrir las dos cosas sin costo, el workflow `.github/workflows/respaldo.yml` corre todos los días en GitHub Actions:

1. Vuelca la base de datos con `pg_dump` (PostgreSQL 17, igual que el servidor):
   - Esquemas `public` y `privado` completos: tablas, funciones, políticas RLS, permisos y datos de todas las empresas.
   - Cuentas de usuario: datos de `auth.users` y `auth.identities`. Las contraseñas van como hash, no en texto.
2. Revisa que el volcado traiga `public.datos` y `auth.users`. Si no, el workflow falla en rojo.
3. Lo comprime y lo cifra de forma **asimétrica** con [`age`](https://github.com/FiloSottile/age): usa la clave **pública** `RESPALDO_AGE_PUBLICA`. Solo la clave **privada** (que guardas tú, fuera de GitHub) puede abrirlo.
4. Lo guarda como artefacto de GitHub por **30 días**. GitHub borra solo los más antiguos.
5. Hace una llamada al proyecto para que Supabase no lo pause. El volcado también cuenta como uso.

**Por qué va cifrado así:** el repositorio es público y cualquiera con cuenta de GitHub puede bajar sus artefactos. Con cifrado asimétrico, en GitHub solo vive la clave **pública** (sirve para cifrar, no para abrir). La clave **privada** nunca pasa por GitHub, así que aunque alguien baje el artefacto no puede descifrarlo ni intentar adivinar una contraseña.

## Configurarlo (una vez)

**1. Crea el par de claves de cifrado, una sola vez.** Con [`age`](https://github.com/FiloSottile/age) instalado:

```bash
age-keygen -o ruta-respaldo-clave.txt
```

Muestra la clave **pública** (`Public key: age1…`) y deja la **privada** (`AGE-SECRET-KEY-1…`) en el archivo. Guarda la privada fuera de GitHub, en un gestor de contraseñas. **Sin ella no se puede abrir ningún respaldo, y nadie la puede recuperar.**

**2. Crea una variable y un secreto en GitHub**, en el repositorio → **Settings → Secrets and variables → Actions**:

| Nombre | Dónde | Valor |
|---|---|---|
| `RESPALDO_AGE_PUBLICA` | pestaña **Variables** → New repository variable | La clave **pública** del paso 1 (empieza con `age1…`). No es secreta. |
| `SUPABASE_DB_PASSWORD` | pestaña **Secrets** → New repository secret | La contraseña de la base de datos. Si no la recuerdas, se cambia en Supabase, en los ajustes de la base de datos. No es la contraseña con la que entras a Ruta, y la app no la usa. |

El workflow arma el resto de la conexión. Usa el *Session pooler*, porque la conexión directa es solo IPv6 y GitHub Actions no la alcanza.

Después, en **Actions → Respaldo diario → Run workflow**, córrelo una vez a mano y revisa que termine en verde.

Nunca pegues la contraseña de la base de datos ni la clave **privada** en un chat, un issue ni un archivo del repositorio.

## Revisar que funciona

- En **Actions → Respaldo diario** cada corrida debe estar en verde, y abajo debe aparecer un artefacto `ruta-AAAA-MM-DDTHHMMZ`.
- GitHub **desactiva los workflows programados si el repositorio pasa 60 días sin commits**. Te avisa por correo. Si pasa, vuelve a activarlo desde la misma pantalla, o haz cualquier commit.
- Si una corrida falla, GitHub le manda un correo al dueño del repositorio.

## Abrir un respaldo

1. En la corrida que quieras, baja el artefacto (llega como `.zip`) y descomprímelo. Queda un archivo `ruta-….tar.gz.age`.
2. Descífralo con tu clave privada y descomprímelo:

   ```bash
   age -d -i ruta-respaldo-clave.txt ruta-AAAA-MM-DDTHHMMZ.tar.gz.age | tar -xzf -
   ```

   Quedan cinco archivos: `esquemas.sql` (estructura y datos de Ruta), `auth.sql` (cuentas de usuario), `envivo.sql` (tablas que avisan cambios en vivo), `filas.txt` (cuántas filas tenía cada tabla) y `permisos.txt` (qué puede hacer cada rol). Los dos últimos sirven para comprobar la restauración.

## Restaurar

`tests/respaldo.sh` ensaya el ciclo completo con datos inventados sobre PostgreSQL 17: volcar, cifrar, abrir, restaurar y comparar. El 30 de diciembre de 2026 se ensayó también en un proyecto de Supabase nuevo, con datos inventados: volvieron las filas y los permisos, y un usuario restaurado pudo entrar, ver solo su empresa y guardar. En ese ensayo los pasos se enviaron con otro programa, no con `psql`. El 31 de diciembre de 2026 se abrió un respaldo real con la clave privada: estaba completo, con las mismas filas que tenía la base. Lo que no se ha hecho es restaurar uno real en un proyecto nuevo.

Restaura siempre en un proyecto **nuevo**, nunca encima del que está funcionando. El script se niega si el proyecto ya tiene datos.

1. Crea un proyecto nuevo en Supabase (plan gratis). En **Connect → Session pooler** están el servidor y el usuario.
2. Con `psql` 17 instalado, abre una terminal en la carpeta del repositorio. Indica la conexión. La contraseña se escribe aparte para que no quede en el historial:

   ```bash
   export PGHOST=aws-…-sa-east-1.pooler.supabase.com PGPORT=5432 PGDATABASE=postgres PGUSER=postgres.ID_DEL_PROYECTO_NUEVO PGSSLMODE=require
   read -rs PGPASSWORD && export PGPASSWORD
   ```

3. Restaura, indicando la carpeta donde quedaron los cinco archivos. Al final compara las filas y los permisos con los del respaldo. Si avisa que algo es distinto, no uses ese proyecto:

   ```bash
   .github/respaldo/restaurar.sh CARPETA
   ```

4. Vuelve a desplegar las funciones de `supabase/functions` y sus secretos (`avisar` se despliega sin exigir JWT). Activa la extensión `pg_net` en **Database → Extensions** y abre una vez `https://ID_DEL_PROYECTO_NUEVO.supabase.co/functions/v1/avisar`: así los avisos al celular usan la dirección nueva. Copia los ajustes de Auth del proyecto anterior: confirmación de correo, largo mínimo de contraseña y URLs del sitio.
5. Cambia `SB_URL` y `SB_KEY` en `app.html`, y `URLB` y `KEY` en `pedir.html`, por los del proyecto nuevo y publica.

## Qué no cubre

- No es una copia al minuto. Si algo se rompe, se pierde lo hecho desde el último respaldo, como máximo un día.
- No guarda los archivos de Storage (Ruta hoy no los usa) ni los ajustes del panel de Supabase.
- Cuando haya clientes pagando, conviene pasar a Supabase Pro (unos US$25 al mes). Trae respaldos diarios automáticos y no pausa el proyecto. Este workflow puede seguir corriendo igual, como segunda copia con 30 días de historia.
