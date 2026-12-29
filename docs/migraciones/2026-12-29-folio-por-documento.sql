-- Un folio solo se reserva para un documento que ya está guardado en la empresa, y cada documento usa un solo folio.
-- APLICADA en producción el 2026-12-29. Orden: 1) esta migración, 2) app.html (guarda antes de timbrar y manda k y n), 3) la función «sii».
-- reservar_folio (la anterior) se conserva por si hay que volver atrás con «sii».
--
-- * El documento tiene que existir como borrador en datos.data.dte, con la misma fecha, RUT del cliente y monto que el
--   timbre. Quién puede crear cada tipo de documento ya lo revisa guardar_datos (privado.revisar_dte).
-- * folios.doc identifica al documento (tipo y número interno, fecha, RUT y monto). Si ya tiene folio, no se le da otro.
-- * Los folios timbrados antes de esta migración quedan con doc nulo y siguen valiendo igual.
alter table public.folios add column doc text check (char_length(doc) between 1 and 300);
create unique index folios_doc_idx on public.folios (empresa_id, td, doc) where doc is not null;
comment on column public.folios.doc is 'Documento al que pertenece el folio: k:n:fecha:rut:monto. Nulo en los folios anteriores al 2026-12-29.';

-- 'ok': se puede firmar; 'usado': el folio es de otro documento; 'propio:N': este documento ya tiene el folio N;
-- 'sin_caf': no hay llave para ese folio; 'sin_doc': el documento no está guardado como borrador en la empresa
create function public.reservar_folio_doc(p_empresa uuid, p_td smallint, p_folio bigint, p_hash text, p_user uuid,
  p_k text, p_n text, p_fe text, p_rr text, p_mnt text)
 returns text
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_doc text := concat_ws(':', p_k, p_n, p_fe, p_rr, p_mnt); f public.folios%rowtype; v_otro bigint;
begin
  if not exists (select 1 from public.caf_llaves c where c.empresa_id = p_empresa and c.td = p_td and p_folio between c.desde and c.hasta) then
    return 'sin_caf';
  end if;
  -- el mismo timbre otra vez (se cortó la conexión antes de guardar)
  if exists (select 1 from public.folios x where x.empresa_id = p_empresa and x.td = p_td and x.folio = p_folio and x.dd_sha1 = p_hash) then
    return 'ok';
  end if;
  if not exists (
    select 1 from public.datos d cross join lateral jsonb_array_elements(privado.lista(d.data->'dte')) v
    where d.empresa_id = p_empresa and v->>'est' = 'borrador' and v->>'td' = p_td::text and v->>'k' = p_k and v->>'n' = p_n
      and v->>'fe' = p_fe and v->'d'->'receptor'->>'rut' = p_rr and v->>'mnt' = p_mnt) then
    return 'sin_doc';
  end if;
  insert into public.folios(empresa_id, td, folio, dd_sha1, user_id, doc) values (p_empresa, p_td, p_folio, p_hash, p_user, v_doc)
    on conflict do nothing;
  if found then return 'ok'; end if;
  select * into f from public.folios x where x.empresa_id = p_empresa and x.td = p_td and x.folio = p_folio;
  if f.doc = v_doc then -- el mismo documento, vuelto a timbrar en su mismo folio (cambia solo la hora del timbre)
    update public.folios x set dd_sha1 = p_hash where x.empresa_id = p_empresa and x.td = p_td and x.folio = p_folio;
    return 'ok';
  end if;
  select x.folio into v_otro from public.folios x where x.empresa_id = p_empresa and x.td = p_td and x.doc = v_doc;
  if found then return 'propio:' || v_otro; end if;
  return 'usado';
end $function$;

revoke execute on function public.reservar_folio_doc(uuid, smallint, bigint, text, uuid, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.reservar_folio_doc(uuid, smallint, bigint, text, uuid, text, text, text, text, text) to service_role;
