-- Prueba del bloqueo de publicación: falla a propósito. Se quita en el cambio siguiente.
do $$ begin raise exception 'falla a propósito'; end $$;
