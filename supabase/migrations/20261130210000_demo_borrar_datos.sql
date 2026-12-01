-- Demo "Real or Stunks?": atender a quien pide borrar sus datos (aviso de privacidad, sección 9). Dos funciones, solo para
-- service_role; no las llama la Edge Function ni la página: se corren a mano cuando llega una solicitud.

-- Borra las respuestas y el apodo de un jugador a partir del identificador que su navegador le enseña en "Your data" (el uuid
-- original). La base solo guarda ese identificador revuelto con el secreto de la función (DEMO_SAL), así que hay que pasarlo:
-- aquí se calcula el mismo hash que calcula la función, sha256('jugador|' || sal || '|' || uuid en minúsculas).
-- Devuelve cuántas filas borró. Si el identificador o la sal no tienen la forma esperada devuelve {"error": ...} en vez de
-- lanzar un error, para que la sal no quede escrita en el registro de errores de la base. Con 0 y 0 no había nada con ese
-- identificador y esa sal: lo usual es un identificador mal copiado o una sal que no es la de la función.
create function public.demo_borrar_jugador(p_identificador text, p_sal text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  j text;
  rondas integer;
  apodos integer;
begin
  if p_identificador is null
     or btrim(p_identificador) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return jsonb_build_object('error', 'identificador');
  end if;
  if p_sal is null or length(p_sal) < 32 then
    return jsonb_build_object('error', 'sal');
  end if;
  j := encode(sha256(convert_to('jugador|' || p_sal || '|' || lower(btrim(p_identificador)), 'UTF8')), 'hex');
  delete from privado.demo_rondas where jugador = j;
  get diagnostics rondas = row_count;
  delete from privado.demo_apodos where jugador = j;
  get diagnostics apodos = row_count;
  return jsonb_build_object('rondas', rondas, 'apodos', apodos);
end;
$$;

-- Quita un apodo por su texto (sin importar mayúsculas), para quien ya no tiene su identificador o para un apodo que no debe
-- estar en la tabla. Las respuestas de ese jugador se quedan, ya sin nombre. Devuelve cuántos quitó (0 o 1).
create function public.demo_quitar_apodo(p_apodo text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  n integer;
begin
  delete from privado.demo_apodos where lower(apodo) = lower(btrim(p_apodo));
  get diagnostics n = row_count;
  return n;
end;
$$;

revoke all on function public.demo_borrar_jugador(text, text) from public, anon, authenticated;
revoke all on function public.demo_quitar_apodo(text) from public, anon, authenticated;
grant execute on function public.demo_borrar_jugador(text, text) to service_role;
grant execute on function public.demo_quitar_apodo(text) to service_role;
