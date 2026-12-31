-- Prueba local de guardar_datos (docs/migraciones/2026-12-29-guardado-valida-movimientos-y-dte.sql y 2026-12-31-contabilidad-solo-admin.sql) en un Postgres vacío (no Supabase).
-- Uso (desde la raíz del repo):
--   createdb ruta_prueba && psql -v ON_ERROR_STOP=1 -q -d ruta_prueba -f tests/guardar-datos.sql
-- Imita lo mínimo de Supabase y ejecuta casos con assert; termina con «guardar-datos: OK».
create schema if not exists auth;
create schema if not exists privado;
create or replace function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('prueba.uid', true), '')::uuid $$;
create table public.miembros (empresa_id uuid not null, user_id uuid not null, rol text not null default 'admin', primary key (empresa_id, user_id));
create table public.datos (empresa_id uuid primary key, data jsonb not null, version bigint not null default 1, updated_at timestamptz not null default now(), updated_by uuid);
create or replace function privado.empresa_activa(uuid) returns boolean language sql stable as $$ select true $$;
create or replace function privado.es_dueno() returns boolean language sql stable as $$ select false $$;
create or replace function privado.sin_llaves(d jsonb) returns jsonb language sql immutable as $$ select d $$;
create or replace function privado.mats_fijos(d jsonb) returns jsonb language sql immutable as $$ select d->'mats' $$;
\i docs/migraciones/2026-12-06-stock-solo-por-movimientos.sql
\i docs/migraciones/2026-12-29-guardado-valida-movimientos-y-dte.sql
\i docs/migraciones/2026-12-31-contabilidad-solo-admin.sql

insert into public.miembros values
  ('00000000-0000-0000-0000-00000000000e', '00000000-0000-0000-0000-0000000000a1', 'admin'),
  ('00000000-0000-0000-0000-00000000000e', '00000000-0000-0000-0000-0000000000b1', 'bodega'),
  ('00000000-0000-0000-0000-00000000000e', '00000000-0000-0000-0000-0000000000c1', 'ventas');
insert into public.datos (empresa_id, data) values ('00000000-0000-0000-0000-00000000000e', '{
  "log": [{"f":"2026-12-01","h":"10:00","u":"A","t":"Inicio"}], "mats": [{"m":"P"}],
  "docs": [{"n":"1","f":"2026-12-01","txt":"","pos":[{"i":1,"bw":"501","m":"P","a":"B1","q":10}]}],
  "st": {"P": {"B1": 10}}, "en": [{"n":"800","va":"1"}], "fac": [{"n":"900"}], "dtenv": [],
  "dte": [{"td":52,"f":1,"k":"en","n":"800","est":"borrador","mnt":100,"d":{"folio":1,"items":[{"qty":1,"prc":100}],"refs":[{"tpo":"801","folio":"9"}]}},
          {"td":33,"f":1,"k":"fac","n":"900","est":"enviado","mnt":100}]}');

-- intenta guardar «dat» como «quien» sobre la versión vigente; null si se guardó (y se deshace)
create or replace function pg_temp.guarda(quien text, dat jsonb, ver bigint default 1) returns text language plpgsql as $$
begin
  perform set_config('prueba.uid', '00000000-0000-0000-0000-0000000000' || quien, true);
  perform * from public.guardar_datos('00000000-0000-0000-0000-00000000000e', dat, ver);
  raise exception 'guardado' using errcode = 'P9999';
exception when sqlstate 'P9999' then return null; when others then return sqlstate || ' ' || sqlerrm;
end $$;
-- lo mismo, pero devuelve cómo quedaron los datos (y se deshace igual)
create or replace function pg_temp.queda(quien text, dat jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  begin
    perform set_config('prueba.uid', '00000000-0000-0000-0000-0000000000' || quien, true);
    perform * from public.guardar_datos('00000000-0000-0000-0000-00000000000e', dat, 1);
    select data into r from public.datos;
    raise exception 'guardado' using errcode = 'P9999';
  exception when sqlstate 'P9999' then null; end;
  return r;
end $$;

do $$
declare d jsonb; v text; x jsonb; k text; adm text := 'a1'; bod text := 'b1'; ven text := 'c1'; q text;
  mov jsonb := '{"n":"2","f":"2026-12-02","txt":"","pos":[{"i":1,"bw":"601","m":"P","a":"B1","q":4}]}';
  dt jsonb := '{"td":52,"f":2,"k":"en","n":"800","est":"timbrado","d":{"folio":2,"items":[]}}';
begin
  select data into d from public.datos;
  -- 1. lo normal se guarda, con los tres roles
  foreach q in array array[adm, bod, ven] loop
    v := pg_temp.guarda(q, jsonb_set(jsonb_set(d, '{docs}', d->'docs' || mov), '{st,P,B1}', '6'));
    assert v is null, '1 despacho normal ' || q || ' → ' || v;
    v := pg_temp.guarda(q, jsonb_set(d, '{log}', d->'log' || '{"f":"2026-12-02","h":"9:05","u":"B","t":"Algo"}'));
    assert v is null, '1 historial normal → ' || v;
  end loop;

  -- 2. movimientos mal formados: no se guardan, con ningún rol
  foreach x in array array['"texto"', '{}', '{"n":7,"f":"2026-12-02","pos":[]}', mov - 'pos', mov - 'n', mov - 'f', jsonb_set(mov, '{n}', '""'),
      jsonb_set(mov, '{n}', '"1"'), jsonb_set(mov, '{pos}', '[]'), jsonb_set(mov, '{pos}', '[null]'), jsonb_set(mov, '{pos,0,q}', '"4"'),
      jsonb_set(mov, '{pos,0,q}', '-4'), jsonb_set(mov, '{pos,0,bw}', '"999"'), jsonb_set(mov, '{pos,0,m}', 'null')]::jsonb[] loop
    foreach q in array array[adm, bod] loop
      v := pg_temp.guarda(q, jsonb_set(d, '{docs}', (d->'docs') || jsonb_build_array(x)));
      assert v = '22023 datos_invalidos:docs', '2 ' || x || ' → ' || coalesce(v, 'se guardó');
    end loop;
  end loop;
  v := pg_temp.guarda(bod, jsonb_set(d, '{docs}', (d->'docs') || jsonb_build_array(mov, mov)));
  assert v = '22023 datos_invalidos:docs', '2 repetido → ' || coalesce(v, 'se guardó');
  assert pg_temp.guarda(bod, jsonb_set(d, '{docs}', '{}')) = '22023 datos_invalidos:docs', '2 no es lista';

  -- 3. historial mal formado
  foreach x in array array['null', '5', '{}', '{"f":"2026-12-02","h":"9:05","u":"B","t":5}', jsonb_build_object('f', '2026-12-02', 'h', '9:05', 'u', 'B', 't', repeat('x', 9000))]::jsonb[] loop
    v := pg_temp.guarda(ven, jsonb_set(d, '{log}', (d->'log') || jsonb_build_array(x)));
    assert v = '22023 datos_invalidos:log', '3 → ' || coalesce(v, 'se guardó');
  end loop;
  assert pg_temp.guarda(ven, jsonb_set(d, '{log}', '[]')) = 'RU403 sin_permiso:historial', '3 no se borra el historial';

  -- 4. documentos electrónicos por rol
  assert pg_temp.guarda(bod, jsonb_set(d, '{dte}', d->'dte' || dt)) is null, '4 bodega agrega guía';
  assert pg_temp.guarda(ven, jsonb_set(d, '{dte}', d->'dte' || dt)) is null, '4 ventas agrega guía';
  assert pg_temp.guarda(ven, jsonb_set(d, '{dte}', d->'dte' || (dt || '{"td":33,"k":"fac","n":"900"}'))) is null, '4 ventas agrega factura';
  foreach x in array array['{"td":33}', '{"td":33,"k":"fac","n":"900"}', '{"n":"no-existe"}', '{"est":"enviado"}', '{"k":null}']::jsonb[] loop
    v := pg_temp.guarda(bod, jsonb_set(d, '{dte}', d->'dte' || (dt || x)));
    assert v = 'RU403 sin_permiso:dte', '4 bodega ' || x || ' → ' || coalesce(v, 'se guardó');
  end loop;
  assert pg_temp.guarda(ven, jsonb_set(d, '{dte}', d->'dte' || (dt || '{"td":33,"k":"fac","n":"no-existe"}'))) = 'RU403 sin_permiso:dte', '4 factura inventada';
  -- timbrar un borrador (con cambio de folio) sí; cambiarle el monto, no
  x := jsonb_set(d, '{dte,0}', (d->'dte'->0) || '{"est":"timbrado","f":5,"ted":"t","ts":"1","tsT":"1"}');
  assert pg_temp.guarda(bod, jsonb_set(x, '{dte,0,d,folio}', '5')) is null, '4 bodega timbra';
  assert pg_temp.guarda(bod, jsonb_set(x, '{dte,0,d,refs,0,folio}', '"10"')) is null, '4 cambia el folio referido';
  assert pg_temp.guarda(bod, jsonb_set(x, '{dte,0,d,items,0,prc}', '999')) = 'RU403 sin_permiso:dte', '4 cambia el precio';
  assert pg_temp.guarda(ven, jsonb_set(d, '{dte,1,mnt}', '5')) = 'RU403 sin_permiso:dte', '4 cambia uno enviado';
  assert pg_temp.guarda(ven, d #- '{dte,1}') = 'RU403 sin_permiso:dte', '4 quita uno';
  assert pg_temp.guarda(ven, jsonb_set(d, '{dtenv}', '[{"id":"E1"}]')) = 'RU403 sin_permiso:dtenv', '4 envíos';
  -- el administrador sí envía
  assert pg_temp.guarda(adm, jsonb_set(jsonb_set(d, '{dtenv}', '[{"id":"E1"}]'), '{dte,0,est}', '"enviado"')) is null, '4 admin envía';

  -- 5. versión vieja: conflicto antes que cualquier otro aviso, y lo de siempre sigue igual
  assert pg_temp.guarda(bod, d || '{"docs": [], "cli": {}}', 0) = 'RU409 conflicto', '5 conflicto primero';
  assert pg_temp.guarda(adm, jsonb_set(d, '{st,P,B1}', '99')) = 'RU403 sin_permiso:stock', '5 stock a mano';
  assert pg_temp.guarda('d1', d) = '42501 sin_acceso', '5 ajeno';

  -- 6. toda hoja de st debe ser un número; un valor no numérico se rechaza (cualquier rol)
  foreach q in array array[adm, bod, ven] loop
    assert pg_temp.guarda(q, jsonb_set(d, '{st,P,B9}', '"777"')) = '22023 datos_invalidos:st', '6 st no numerico en par nuevo ('||q||')';
    assert pg_temp.guarda(q, jsonb_set(d, '{st,GHOST}', '{"B1":"5"}')) = '22023 datos_invalidos:st', '6 st no numerico en producto nuevo ('||q||')';
  end loop;
  -- un número en un par nuevo sin movimiento que lo respalde sigue llegando al control de stock (no lo tapa la forma)
  assert pg_temp.guarda(bod, jsonb_set(d, '{st,P,B9}', '7')) = 'RU403 sin_permiso:stock', '6 st numero nuevo sin movimiento';

  -- 7. un no-admin no puede CREAR una sección de configuración ausente (sii/ven no las siembra vacio())
  assert pg_temp.guarda(bod, d || '{"sii":{"amb":"prod"}}') = 'RU403 sin_permiso:sii', '7 bodega crea sii';
  assert pg_temp.guarda(ven, d || '{"voc":{"1":{"bebida":"100001"}},"quien":{"rosa":"1"}}') is null, '7 ventas guarda cómo llama cada cliente a los productos';
  assert pg_temp.guarda(ven, d || '{"ven":[{"id":1,"n":"x"}]}') = 'RU403 sin_permiso:ven', '7 ventas crea ven';
  assert pg_temp.guarda(adm, d || '{"ven":[{"id":1,"n":"x"}]}') is null, '7 admin si puede crear ven';

  -- 8. contabilidad: un no-admin no puede ALTERAR libros existentes, pero sí enviar los vacíos por defecto (empresa nueva)
  assert pg_temp.guarda(bod, d || '{"cc":[["ADM","Administración"]],"asi":[],"fp":[]}') is null, '8 bodega envia contab por defecto (empresa nueva)';
  -- 9. una sección contable que falta: solo la crea el administrador. A los demás se les guarda el resto de su trabajo
  foreach q in array array[bod, ven] loop
    foreach k in array array['asi','fp','af','pres','cierre','cierreH','cc','ctas','bh'] loop
      foreach x in array array['[{"n":1,"m":999}]', '{"2026-12":{"5201|ADM":1}}', '[]', '{}', 'null', '"x"']::jsonb[] loop
        dt := pg_temp.queda(q, jsonb_set(jsonb_set(d, '{docs}', d->'docs' || mov), '{st,P,B1}', '6') || jsonb_build_object(k, x));
        assert not dt ? k, '9 ' || q || ' crea ' || k || ' con ' || x;
        assert dt = jsonb_set(jsonb_set(d, '{docs}', d->'docs' || mov), '{st,P,B1}', '6'), '9 ' || q || ' pierde otra cosa con ' || k;
      end loop;
    end loop;
  end loop;
  foreach k in array array['asi','fp','af','pres','cierre','cierreH','cc','ctas','bh'] loop
    assert pg_temp.queda(adm, d || jsonb_build_object(k, '[{"n":1}]'::jsonb)) -> k = '[{"n":1}]', '9 el administrador sí crea ' || k;
  end loop;
  update public.datos set data = data || '{"fp":[{"n":1,"folio":"5","m":100}],"asi":[{"n":"M00001","gl":"x"}]}';
  assert pg_temp.guarda(bod, (select data from public.datos) || '{"fp":[{"n":1,"folio":"5","m":999}]}') = 'RU403 sin_permiso:fp', '8 bodega altera fp';
  assert pg_temp.guarda(ven, (select data from public.datos) || '{"asi":[]}') = 'RU403 sin_permiso:asi', '8 ventas borra asi';
  assert pg_temp.guarda(adm, (select data from public.datos) || '{"fp":[{"n":1,"folio":"5","m":999}]}') is null, '8 admin si puede ajustar fp';
end $$;
select 'guardar-datos: OK';
