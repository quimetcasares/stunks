-- Demo "Real or Stunks?": lo que un abuso le puede costar a la base. Sigue sobre 20261124180000_demo_real_o_stunks.sql y
-- 20261124190000_demo_tabla.sql; todo en el esquema privado y solo con service_role, como lo anterior.
--
--   1. El límite por hora ya no escribe cuando el cubo se pasó: antes cada llamada rechazada era un upsert y un delete.
--      Además cuenta varios cubos en una sola llamada (la red y la IP) y la limpieza de huellas viejas corre una vez por hora.
--   2. Una IPv6 cuenta también por su red (/48): el tope de corridas de Ranked por día se lleva por huella de IP y por red,
--      y hay un techo global de corridas de Ranked por hora. Los tres son parámetros de privado.demo_config.
--   3. El apodo solo se puede poner después de terminar una corrida de Ranked (antes bastaba una respuesta de Free).
--   4. La ronda es solo de precio: demo_servir manda de cada vela apertura, máximo, mínimo y cierre, y nada más. El volumen
--      se queda guardado en la base y no sale mientras el parámetro mandar_volumen esté en 0.
--   5. Free Play no revela una gráfica de Ranked que todavía se pueda contestar: las de un día de Ranked entran a Free Play
--      media hora después de la medianoche de Nueva York, y desde ese mismo momento ya no se acepta la respuesta a una gráfica
--      de Ranked de ese día que se quedó servida sin contestar.

-- ─── 1. Límite por hora ──────────────────────────────────────────────────────────────────────────────────────────────

-- Una sola fila: la última hora en que se limpiaron las huellas viejas. Quien logra moverla a la hora en curso hace la limpieza.
create table privado.demo_limpieza (
  uno boolean primary key default true check (uno),
  hora timestamptz not null
);
insert into privado.demo_limpieza (hora) values ('epoch');
alter table privado.demo_limpieza enable row level security;
revoke all on privado.demo_limpieza from public, anon, authenticated;

-- Borra las huellas de más de 24 horas (las de llamadas por hora y las de corridas de Ranked por día), una vez por hora: la hace
-- la primera llamada de cada hora y las demás no escriben nada. Una huella dura, como mucho, 25 horas mientras haya visitas; si
-- nadie llama al servicio, hasta la siguiente llamada de cualquiera.
create function privado.demo_limpiar()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  ahora timestamptz := date_trunc('hour', now());
begin
  update privado.demo_limpieza set hora = ahora where hora < ahora;
  if found then
    delete from privado.demo_limite where hora < ahora - interval '24 hours';
    delete from privado.demo_corridas_ip where desde < now() - interval '24 hours';
  end if;
end;
$$;

-- Cuenta una llamada en cada cubo de la hora (hashes: la red, la IP, el navegador...), en orden, y devuelve 0 si todos siguen
-- dentro de su máximo o el lugar (desde 1) del primero que ya se pasó. Un cubo que ya se pasó no se escribe: la llamada solo
-- lee su fila y regresa, así que insistir desde una IP bloqueada no le cuesta escrituras a la base. Los cubos anteriores al que
-- se pasó sí cuentan esa llamada.
drop function public.demo_limite(text, integer);
create function public.demo_limites(p_cubos text[], p_max integer[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  ahora timestamptz := date_trunc('hour', now());
  n integer;
begin
  if p_cubos is null or p_max is null or array_ndims(p_cubos) <> 1 or array_ndims(p_max) <> 1
     or cardinality(p_cubos) <> cardinality(p_max) or cardinality(p_cubos) not between 1 and 4
     or array_position(p_cubos, null) is not null or array_position(p_max, null) is not null then
    raise exception 'cubos inválidos' using errcode = '22023';
  end if;
  perform privado.demo_limpiar();
  for i in 1 .. cardinality(p_cubos) loop
    select cuenta into n from privado.demo_limite where ip_hash = p_cubos[i] and hora = ahora;
    if found and n >= p_max[i] then
      return i;
    end if;
    insert into privado.demo_limite as l (ip_hash, hora, cuenta) values (p_cubos[i], ahora, 1)
    on conflict (ip_hash, hora) do update set cuenta = l.cuenta + 1;
  end loop;
  return 0;
end;
$$;

-- ─── 2. Topes de corridas de Ranked: por huella de IP, por red y global por hora ─────────────────────────────────────

-- tope_corridas_red: corridas de Ranked que puede empezar una misma red (el /48 de una IPv6) en un día; 0 = sin tope. Más ancho
--   que el de la huella de IP porque una red así la comparten muchas casas o muchos celulares.
-- tope_corridas_hora: corridas de Ranked que se pueden empezar entre todos en una hora; 0 = sin techo. Acota cuánto puede crecer
--   la base (y cuánto se pueden ensuciar los resultados) en el peor abuso; va muy por encima de un día bueno.
insert into privado.demo_config (clave, valor) values ('tope_corridas_red', 500), ('tope_corridas_hora', 5000);

-- mandar_volumen: 0 = la respuesta de demo_servir no lleva el volumen de las velas (ronda solo de precio); 1 = lo lleva.
--   Viene en 0: con el volumen a la vista, una regresión sencilla distingue las dos fuentes mucho mejor que solo con el precio,
--   así que esta ronda evalúa solo el comportamiento del precio. Se fija antes de activar el grupo y no se cambia a media ronda.
insert into privado.demo_config (clave, valor) values ('mandar_volumen', 0);

-- El "día cerrado": la fecha de Nueva York de hace media hora. Un día de Ranked se da por cerrado cuando esta fecha ya lo pasó,
-- o sea a las 00:30 de Nueva York del día siguiente. La usan demo_servir (qué días de Ranked ya pueden salir en Free Play, que
-- dice al instante qué era cada gráfica) y demo_responder (hasta cuándo se acepta la respuesta a una gráfica de Ranked ya
-- servida). Al usar las dos el mismo reloj, lo que Free Play revela ya no se puede contestar en Ranked. La media hora deja
-- terminar a quien estaba a media gráfica a la medianoche.
create function privado.demo_dia_cerrado(p_ahora timestamptz default now())
returns date
language sql
stable
set search_path = ''
as $$
  select ((p_ahora at time zone 'America/New_York') - interval '30 minutes')::date;
$$;
revoke all on function privado.demo_dia_cerrado(timestamptz) from public, anon, authenticated;

-- La siguiente gráfica del jugador. Igual que antes (ver 20261124180000_demo_real_o_stunks.sql) salvo al empezar una corrida de
-- Ranked: ahí se revisan, en este orden, el techo global de la hora ('lleno'), el tope de la red y el de la huella de IP ('tope'),
-- y solo si pasan los tres se cuenta la corrida en cada uno. `huella_n` sigue siendo el número de corrida de la huella de IP.
-- De las velas guardadas solo salen las claves que se nombran al final (o, h, l, c y, si mandar_volumen = 1, v): cualquier otro
-- dato por vela que hubiera en la fila se queda en la base.
-- Free Play sirve la reserva y los días de Ranked ya cerrados (idx_libre, con privado.demo_dia_cerrado): nunca el de hoy ni uno futuro.
drop function public.demo_servir(text, text, integer, text);
create function public.demo_servir(
  p_jugador text,
  p_modo text,
  p_min_ms integer,
  p_ip_hash text default null,
  p_red_hash text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  g privado.demo_grupos;
  v privado.demo_ventanas;
  r privado.demo_rondas;
  hoy date := (now() at time zone 'America/New_York')::date;
  esta_hora timestamptz := date_trunc('hour', now());
  idx integer;
  idx_libre integer;
  hechas integer;
  pares integer[];
  huella integer;
  cuenta integer;
  cuenta_red integer;
  en_la_hora integer;
  tope integer;
begin
  if p_modo not in ('reto', 'libre') then
    raise exception 'modo inválido' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('demo:' || p_jugador, 0));

  select * into g from privado.demo_grupos where activo;
  if not found then
    return jsonb_build_object('estado', 'sin-grupo');
  end if;
  idx := hoy - g.inicia;
  idx_libre := privado.demo_dia_cerrado() - g.inicia;

  -- ¿Ya tiene una sin contestar?
  select * into r from privado.demo_rondas
    where jugador = p_jugador and modo = p_modo and respondida_en is null and (p_modo = 'libre' or reto_fecha = hoy)
    order by servida_en limit 1;
  if found then
    select * into v from privado.demo_ventanas where id = r.ventana_id;
  elsif p_modo = 'reto' then
    if idx < 0 or idx > 29 then
      return jsonb_build_object('estado', 'sin-reto');
    end if;
    select count(*) into hechas from privado.demo_rondas where jugador = p_jugador and modo = 'reto' and reto_fecha = hoy;
    if hechas >= 10 then
      return jsonb_build_object('estado', 'terminado', 'revelacion', privado.demo_revelacion(p_jugador, hoy));
    end if;
    select w.* into v from privado.demo_ventanas w
      where w.grupo = g.grupo and w.reto_dia = idx
        and not exists (select 1 from privado.demo_rondas x where x.jugador = p_jugador and x.ventana_id = w.id)
      order by md5(p_jugador || w.id::text) limit 1;
    if not found then
      return jsonb_build_object('estado', 'sin-reto');
    end if;
    -- Corrida nueva: primero se revisan los tres topes sin contar nada y, si pasan, se cuenta en los tres. Las demás rondas de
    -- la corrida heredan el número de corrida de la primera. (Las huellas viejas las borra demo_limpiar, una vez por hora.)
    if hechas = 0 then
      tope := coalesce((select valor from privado.demo_config where clave = 'tope_corridas_hora'), 0);
      if tope > 0 then
        select l.cuenta into en_la_hora from privado.demo_limite l where l.ip_hash = 'global|corridas' and l.hora = esta_hora;
        if coalesce(en_la_hora, 0) >= tope then
          return jsonb_build_object('estado', 'lleno');
        end if;
      end if;
      if p_red_hash is not null then
        insert into privado.demo_corridas_ip (ip_hash) values (p_red_hash) on conflict (ip_hash) do nothing;
        select corridas into cuenta_red from privado.demo_corridas_ip where ip_hash = p_red_hash for update;
        tope := coalesce((select valor from privado.demo_config where clave = 'tope_corridas_red'), 0);
        if tope > 0 and cuenta_red >= tope then
          return jsonb_build_object('estado', 'tope');
        end if;
      end if;
      if p_ip_hash is not null then
        insert into privado.demo_corridas_ip (ip_hash) values (p_ip_hash) on conflict (ip_hash) do nothing;
        select corridas into cuenta from privado.demo_corridas_ip where ip_hash = p_ip_hash for update;
        tope := coalesce((select valor from privado.demo_config where clave = 'tope_corridas_ip'), 0);
        if tope > 0 and cuenta >= tope then
          return jsonb_build_object('estado', 'tope');
        end if;
        update privado.demo_corridas_ip set corridas = corridas + 1 where ip_hash = p_ip_hash;
        huella := cuenta + 1;
      end if;
      if p_red_hash is not null then
        update privado.demo_corridas_ip set corridas = corridas + 1 where ip_hash = p_red_hash;
      end if;
      insert into privado.demo_limite as l (ip_hash, hora, cuenta) values ('global|corridas', esta_hora, 1)
      on conflict (ip_hash, hora) do update set cuenta = l.cuenta + 1;
    else
      select huella_n into huella from privado.demo_rondas where jugador = p_jugador and modo = 'reto' and reto_fecha = hoy and n = 1;
    end if;
    insert into privado.demo_rondas (jugador, ventana_id, modo, reto_fecha, n, huella_n)
      values (p_jugador, v.id, 'reto', hoy, hechas + 1, huella) returning * into r;
  else
    select count(*) into hechas from privado.demo_rondas where jugador = p_jugador and modo = 'libre';
    hechas := hechas % 10; -- lugar dentro de la tanda de 10
    select coalesce(array_agg(t.par), '{}') into pares
      from (
        select w.par from privado.demo_rondas x join privado.demo_ventanas w on w.id = x.ventana_id
        where x.jugador = p_jugador and x.modo = 'libre' order by x.servida_en desc limit hechas
      ) t;
    select w.* into v from privado.demo_ventanas w
      where w.grupo = g.grupo and (w.reto_dia is null or w.reto_dia < idx_libre)
        and not exists (select 1 from privado.demo_rondas x where x.jugador = p_jugador and x.ventana_id = w.id)
        and w.par <> all (pares)
      order by random() limit 1;
    if not found then
      -- Sin la regla de las parejas juntas, para no dejar a nadie sin gráfica por eso.
      select w.* into v from privado.demo_ventanas w
        where w.grupo = g.grupo and (w.reto_dia is null or w.reto_dia < idx_libre)
          and not exists (select 1 from privado.demo_rondas x where x.jugador = p_jugador and x.ventana_id = w.id)
        order by random() limit 1;
    end if;
    if not found then
      return jsonb_build_object('estado', 'agotado');
    end if;
    insert into privado.demo_rondas (jugador, ventana_id, modo, n) values (p_jugador, v.id, 'libre', hechas + 1) returning * into r;
  end if;

  return jsonb_build_object(
    'estado', 'ok',
    'ronda', r.ronda,
    'n', r.n,
    'de', 10,
    'espera_ms', case when r.modo = 'reto' then greatest(0, p_min_ms - floor(extract(epoch from (now() - r.servida_en)) * 1000)::integer) else 0 end,
    'velas', jsonb_build_object('o', v.velas -> 'o', 'h', v.velas -> 'h', 'l', v.velas -> 'l', 'c', v.velas -> 'c')
      || case
        when coalesce((select valor from privado.demo_config where clave = 'mandar_volumen'), 0) = 1 and v.velas ? 'v'
          then jsonb_build_object('v', v.velas -> 'v')
        else '{}'::jsonb
      end
  );
end;
$$;

-- Contestar una ronda. Igual que antes (ver 20261124180000_demo_real_o_stunks.sql) salvo una cosa: una gráfica de Ranked se
-- contesta mientras su día no esté cerrado (privado.demo_dia_cerrado). Después responde 'no-existe', como cualquier ronda que
-- no se puede contestar: sus gráficas ya salen en Free Play con la respuesta a la vista. A lo más era una gráfica por corrida
-- (la que se quedó servida sin contestar), pero era una gráfica de Ranked con la respuesta ya publicada.
create or replace function public.demo_responder(p_ronda uuid, p_jugador text, p_dijo text, p_min_ms integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r privado.demo_rondas;
  era text;
  pasado integer;
begin
  if p_dijo not in ('real', 'stunks') then
    raise exception 'respuesta inválida' using errcode = '22023';
  end if;
  select * into r from privado.demo_rondas where ronda = p_ronda and jugador = p_jugador for update;
  if not found then
    return jsonb_build_object('estado', 'no-existe');
  end if;
  if r.respondida_en is not null then
    return jsonb_build_object('estado', 'ya');
  end if;
  if r.modo = 'reto' and r.reto_fecha < privado.demo_dia_cerrado() then
    return jsonb_build_object('estado', 'no-existe');
  end if;
  pasado := floor(extract(epoch from (now() - r.servida_en)) * 1000)::integer;
  if r.modo = 'reto' and pasado < p_min_ms then
    return jsonb_build_object('estado', 'pronto', 'espera_ms', p_min_ms - pasado);
  end if;
  select fuente into era from privado.demo_ventanas where id = r.ventana_id;
  update privado.demo_rondas set respondida_en = now(), dijo = p_dijo, acerto = (p_dijo = era) where ronda = p_ronda;
  if r.modo = 'libre' then
    return jsonb_build_object('estado', 'ok', 'acerto', p_dijo = era, 'era', era);
  end if;
  -- Ranked: solo "recibida". Con la décima, las 10 juntas.
  if (select count(*) from privado.demo_rondas where jugador = p_jugador and modo = 'reto' and reto_fecha = r.reto_fecha and respondida_en is not null) >= 10 then
    return jsonb_build_object('estado', 'ok', 'recibida', true, 'n', r.n, 'revelacion', privado.demo_revelacion(p_jugador, r.reto_fecha));
  end if;
  return jsonb_build_object('estado', 'ok', 'recibida', true, 'n', r.n);
end;
$$;

-- ─── 3. Apodo solo después de una corrida de Ranked completa ─────────────────────────────────────────────────────────

-- Pone el apodo del jugador. Hace falta haber terminado al menos una corrida de Ranked (las 10 de un día): reservar un nombre
-- con una sola respuesta de Free era gratis. Devuelve 'ok', 'invalido', 'prohibido', 'ocupado' o 'sin-rondas'.
create or replace function public.demo_apodo(p_jugador text, p_apodo text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_apodo is null or p_apodo !~ '^[A-Za-z0-9_.-][A-Za-z0-9_. -]{1,14}[A-Za-z0-9_.-]$' or p_apodo ~ '  ' then
    return 'invalido';
  end if;
  if exists (select 1 from privado.demo_apodos_prohibidos where p_apodo ~* patron) then
    return 'prohibido';
  end if;
  if not exists (select 1 from privado.demo_ranked_completo(p_jugador)) then
    return 'sin-rondas';
  end if;
  begin
    insert into privado.demo_apodos as a (jugador, apodo) values (p_jugador, p_apodo)
    on conflict (jugador) do update set apodo = excluded.apodo;
  exception when unique_violation then
    return 'ocupado';
  end;
  return 'ok';
end;
$$;

revoke all on function privado.demo_limpiar() from public, anon, authenticated;
revoke all on function public.demo_limites(text[], integer[]) from public, anon, authenticated;
revoke all on function public.demo_servir(text, text, integer, text, text) from public, anon, authenticated;
revoke all on function public.demo_apodo(text, text) from public, anon, authenticated;
grant execute on function public.demo_limites(text[], integer[]) to service_role;
grant execute on function public.demo_servir(text, text, integer, text, text) to service_role;
grant execute on function public.demo_apodo(text, text) to service_role;
