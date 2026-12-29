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

**1. Crea el par de claves de cifrado (en tu computador, una sola vez):**

```bash
age-keygen -o ruta-respaldo-clave.txt
```

Esto imprime la clave **pública** (`Public key: age1…`) y guarda la **privada** en `ruta-respaldo-clave.txt`. Guarda ese archivo fuera de GitHub (un gestor de contraseñas o un lugar seguro). **Sin la clave privada no se puede abrir ningún respaldo, y nadie la puede recuperar.** (En Mac/Linux: `brew install age` o el gestor de paquetes; en Windows, descárgalo de su [página de releases](https://github.com/FiloSottile/age/releases).)

**2. Crea un secreto y una variable en GitHub**, en el repositorio → **Settings → Secrets and variables → Actions**:

| Nombre | Dónde | Valor |
|---|---|---|
| `SUPABASE_DB_URL` | pestaña **Secrets** → New repository secret | La conexión a la base de datos. En Supabase, abre el proyecto, pulsa **Connect** (arriba), elige **Session pooler** y copia la URI. Tiene la forma `postgresql://postgres.npqdbpltdwmtoojoomlx:[CONTRASEÑA]@aws-…-sa-east-1.pooler.supabase.com:5432/postgres`. Reemplaza `[CONTRASEÑA]` por la contraseña de la base de datos. Si no la recuerdas, se cambia en Project Settings → Database. Usa el *Session pooler*, porque la conexión directa es solo IPv6 y GitHub Actions no la alcanza. |
| `RESPALDO_AGE_PUBLICA` | pestaña **Variables** → New repository variable | La clave **pública** del paso 1 (empieza con `age1…`). Es pública, no es secreta. |

Después, en **Actions → Respaldo diario → Run workflow**, córrelo una vez a mano y revisa que termine en verde.

Nunca pegues `SUPABASE_DB_URL` ni la clave **privada** en un chat, un issue ni un archivo del repositorio. (La clave pública sí puede ir a la vista.)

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

   Quedan dos archivos: `esquemas.sql` (estructura y datos de Ruta) y `auth.sql` (cuentas de usuario).

## Restaurar

> **Aún no probado de punta a punta.** Antes de depender de esto, conviene hacer un ensayo una vez en un proyecto de Supabase nuevo y vacío.

Restaura siempre en un proyecto **nuevo**, nunca encima del que está funcionando.

1. Crea un proyecto nuevo en Supabase (plan gratis) y copia su URI de *Session pooler* como arriba.
2. El volcado trae `CREATE SCHEMA public;`, y ese esquema ya existe en todo proyecto de Supabase. Coméntalo:

   ```bash
   sed -i 's/^CREATE SCHEMA public;/-- &/' esquemas.sql
   ```

3. Carga primero las cuentas y después los datos de Ruta. Las tablas de Ruta apuntan a los usuarios.

   ```bash
   psql "URI_DEL_PROYECTO_NUEVO" --single-transaction -v ON_ERROR_STOP=1 \
     -c 'SET session_replication_role = replica' -f auth.sql
   psql "URI_DEL_PROYECTO_NUEVO" --single-transaction -v ON_ERROR_STOP=1 -f esquemas.sql
   ```

4. Vuelve a desplegar la función `sii` (`supabase/functions/sii`). Copia los ajustes de Auth del proyecto anterior: confirmación de correo, largo mínimo de contraseña y URLs del sitio.
5. Cambia `SB_URL` y `SB_KEY` en `app.html` por los del proyecto nuevo y publica.

## Qué no cubre

- No es una copia al minuto. Si algo se rompe, se pierde lo hecho desde el último respaldo, como máximo un día.
- No guarda los archivos de Storage (Ruta hoy no los usa) ni los ajustes del panel de Supabase.
- Cuando haya clientes pagando, conviene pasar a Supabase Pro (unos US$25 al mes). Trae respaldos diarios automáticos y no pausa el proyecto. Este workflow puede seguir corriendo igual, como segunda copia con 30 días de historia.
