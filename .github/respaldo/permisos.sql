-- Qué puede hacer cada rol en Ruta: una línea por función, tabla, regla y esquema. No lee datos de las empresas.
select 'funcion ' || p.oid::regprocedure || ' definer=' || p.prosecdef || ' config=' || coalesce(p.proconfig::text, '-') || ' ' || string_agg(r || '=' || has_function_privilege(r, p.oid, 'execute'), ' ' order by r)
from pg_proc p, unnest(array['anon', 'authenticated', 'service_role']) r where p.pronamespace in ('public'::regnamespace, 'privado'::regnamespace) group by p.oid order by 1;
select 'tabla ' || c.oid::regclass || ' rls=' || c.relrowsecurity || ' ' || string_agg(r || ':' || x || '=' || has_table_privilege(r, c.oid, x), ' ' order by r, x)
from pg_class c, unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger']) x
where c.relkind in ('r', 'v', 'm', 'p') and c.relnamespace in ('public'::regnamespace, 'privado'::regnamespace) group by c.oid order by 1;
select 'columna ' || c.oid::regclass || '.' || a.attname || ' ' || a.attacl::text
from pg_attribute a join pg_class c on c.oid = a.attrelid where a.attacl is not null and c.relnamespace in ('public'::regnamespace, 'privado'::regnamespace) order by 1;
select 'regla ' || tablename || ' ' || policyname || ' ' || permissive || ' ' || cmd || ' ' || roles::text || ' ' || md5(coalesce(qual, '-') || '|' || coalesce(with_check, '-')) from pg_policies where schemaname in ('public', 'privado') order by 1;
select 'esquema ' || n || ' ' || string_agg(r || '=' || has_schema_privilege(r, n, 'usage') || '/' || has_schema_privilege(r, n, 'create'), ' ' order by r)
from unnest(array['public', 'privado']) n, unnest(array['anon', 'authenticated', 'service_role']) r group by n order by 1;
