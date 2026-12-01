-- Demo "Real or Stunks?": el límite que no escribe cuando el cubo ya se pasó, la limpieza una vez por hora, los topes de corridas
-- por red y global por hora, el apodo solo tras una corrida de Ranked completa, las funciones para borrar datos y que la
-- respuesta de una ronda no lleve el volumen.
-- Corre con `npm run db:probar` (Supabase local); todo se deshace al terminar.
begin;
create extension if not exists pgtap with schema extensions;
select plan(80);

-- ─── Nadie de fuera ejecuta nada ─────────────────────────────────────────────────────────────────────────────────────
set local role anon;
select throws_ok($$select public.demo_limites(array['x'], array[10])$$, '42501', null, 'anon no usa el límite');
select throws_ok($$select public.demo_borrar_jugador('3f2a9d1c-8b7e-4c55-9a0e-1d2c3b4a5f60', repeat('s', 40))$$, '42501', null, 'anon no borra datos');
select throws_ok($$select public.demo_quitar_apodo('Ana')$$, '42501', null, 'anon no quita apodos');
select throws_ok('select * from privado.demo_limpieza', '42501', null, 'anon no lee la marca de limpieza');
reset role;
set local role authenticated;
select throws_ok($$select public.demo_limites(array['x'], array[10])$$, '42501', null, 'una cuenta no usa el límite');
select throws_ok($$select public.demo_borrar_jugador('3f2a9d1c-8b7e-4c55-9a0e-1d2c3b4a5f60', repeat('s', 40))$$, '42501', null, 'una cuenta no borra datos');
select throws_ok($$select public.demo_quitar_apodo('Ana')$$, '42501', null, 'una cuenta no quita apodos');
select throws_ok($$select privado.demo_limpiar()$$, '42501', null, 'una cuenta no corre la limpieza');
reset role;
set local role service_role;
select lives_ok($$select public.demo_limites(array['servicio'], array[5])$$, 'la llave de servicio sí usa el límite');
select lives_ok($$select public.demo_quitar_apodo('nadie')$$, 'y las funciones de borrado');
reset role;
select hasnt_function('public', 'demo_limite', array['text', 'integer'], 'la función vieja del límite ya no existe');

-- ─── El límite: cuenta igual que antes y no escribe cuando el cubo ya se pasó ─────────────────────────────────────────
select is(public.demo_limites(array['ip1'], array[2]), 0, 'primera llamada dentro del límite');
select is(public.demo_limites(array['ip1'], array[2]), 0, 'segunda dentro');
select is(public.demo_limites(array['ip1'], array[2]), 1, 'la tercera se pasa');
select is((select cuenta from privado.demo_limite where ip_hash = 'ip1'), 2, 'la llamada rechazada no sumó');

-- Una llamada rechazada no escribe nada: ni la fila del cubo ni ninguna otra de la tabla cambian (xmin y ctid iguales).
create temp table antes as select ip_hash, hora, cuenta, xmin::text as x, ctid::text as c from privado.demo_limite;
select is(public.demo_limites(array['ip1'], array[2]), 1, 'sigue pasada');
select is(public.demo_limites(array['ip1'], array[2]), 1, 'y otra vez');
select is(
  (select count(*) from privado.demo_limite l join antes a using (ip_hash, hora) where l.cuenta = a.cuenta and l.xmin::text = a.x and l.ctid::text = a.c),
  (select count(*) from antes),
  'insistir desde un cubo ya pasado no escribe ninguna fila del límite'
);
select is((select count(*) from privado.demo_limite), (select count(*) from antes), 'ni crea filas');

-- Varios cubos en una llamada: en orden, y el que ya se pasó corta ahí.
select is(public.demo_limites(array['red1', 'ipA'], array[3, 1]), 0, 'red e IP dentro');
select is(public.demo_limites(array['red1', 'ipA'], array[3, 1]), 2, 'la IP (segundo cubo) se pasa');
select is((select cuenta from privado.demo_limite where ip_hash = 'red1'), 2, 'la red sí contó esa llamada');
select is(public.demo_limites(array['red1', 'ipB'], array[3, 1]), 0, 'otra IP de la misma red entra (tercera de la red)');
select is(public.demo_limites(array['red1', 'ipC'], array[3, 1]), 1, 'la red (primer cubo) se pasa');
select is((select count(*) from privado.demo_limite where ip_hash = 'ipC'), 0::bigint, 'y la IP de después ni se toca');
select throws_ok($$select public.demo_limites(array['a', 'b'], array[1])$$, '22023', null, 'cubos y máximos de distinto largo no valen');
select throws_ok($$select public.demo_limites('{}'::text[], '{}'::integer[])$$, '22023', null, 'sin cubos no vale');
select throws_ok($$select public.demo_limites(array['a', null], array[1, 1])$$, '22023', null, 'un cubo nulo no vale');

-- ─── La limpieza corre una vez por hora, y la hace la primera llamada de la hora ──────────────────────────────────────
insert into privado.demo_limite (ip_hash, hora, cuenta)
  values ('viejo', date_trunc('hour', now()) - interval '30 hours', 5), ('reciente', date_trunc('hour', now()) - interval '10 hours', 5);
insert into privado.demo_corridas_ip (ip_hash, desde, corridas) values ('vieja', now() - interval '30 hours', 3), ('de-hoy', now() - interval '3 hours', 1);
select public.demo_limites(array['otra'], array[5]);
select is((select count(*) from privado.demo_limite where ip_hash = 'viejo'), 1::bigint, 'en la misma hora ya se limpió: una llamada más no vuelve a limpiar');
update privado.demo_limpieza set hora = date_trunc('hour', now()) - interval '1 hour';
select public.demo_limites(array['otra'], array[5]);
select is((select count(*) from privado.demo_limite where ip_hash = 'viejo'), 0::bigint, 'la primera llamada de la hora borra la huella de más de 24 horas');
select is((select count(*) from privado.demo_limite where ip_hash = 'reciente'), 1::bigint, 'la de 10 horas se queda');
select is((select count(*) from privado.demo_corridas_ip where ip_hash = 'vieja'), 0::bigint, 'el conteo de corridas de más de 24 horas también se borra');
select is((select count(*) from privado.demo_corridas_ip where ip_hash = 'de-hoy'), 1::bigint, 'y el de hoy se queda');
select is((select hora from privado.demo_limpieza), date_trunc('hour', now()), 'la marca queda en la hora en curso');
-- Una huella de la hora H se borra con la primera llamada de la hora H + 25: dura 25 horas como mucho mientras haya llamadas.
insert into privado.demo_limite (ip_hash, hora, cuenta)
  values ('h24', date_trunc('hour', now()) - interval '24 hours', 1), ('h25', date_trunc('hour', now()) - interval '25 hours', 1);
update privado.demo_limpieza set hora = date_trunc('hour', now()) - interval '1 hour';
select public.demo_limites(array['otra'], array[5]);
select is((select array_agg(ip_hash order by ip_hash) from privado.demo_limite where ip_hash in ('h24', 'h25')), array['h24'], 'la de hace 25 horas se borra y la de hace 24 todavía no');
-- Un cubo ya pasado tampoco escribe la marca de limpieza.
create temp table marca as select xmin::text as x from privado.demo_limpieza;
select public.demo_limites(array['ip1'], array[2]);
select is((select xmin::text from privado.demo_limpieza), (select x from marca), 'la llamada rechazada no toca la marca de limpieza');

-- ─── Topes de corridas de Ranked: por red y global por hora ───────────────────────────────────────────────────────────
insert into privado.demo_grupos (grupo, inicia, activo) values ('prueba', (now() at time zone 'America/New_York')::date, true);
insert into privado.demo_ventanas (id, grupo, fuente, par, reto_dia, reto_pos, origen, velas)
  select gen_random_uuid(), 'prueba', case when i < 5 then 'real' else 'stunks' end, i + 1, 0, i, 'o', '{}'::jsonb from generate_series(0, 9) i;
insert into privado.demo_ventanas (id, grupo, fuente, par, origen, velas)
  select gen_random_uuid(), 'prueba', 'real', 100 + i, 'o', '{}'::jsonb from generate_series(1, 20) i;

select is((select valor from privado.demo_config where clave = 'tope_corridas_red'), 500, 'el tope por red viene en 500');
select is((select valor from privado.demo_config where clave = 'tope_corridas_hora'), 5000, 'el techo global por hora viene en 5000');

update privado.demo_config set valor = 2 where clave = 'tope_corridas_red';
select is(public.demo_servir('r1', 'reto', 0, 'ip-1', 'red-A') ->> 'estado', 'ok', 'primera corrida de la red A');
select is(public.demo_servir('r2', 'reto', 0, 'ip-2', 'red-A') ->> 'estado', 'ok', 'segunda, desde otra /64 de la misma red');
select is(public.demo_servir('r3', 'reto', 0, 'ip-3', 'red-A') ->> 'estado', 'tope', 'la tercera ya no entra aunque venga de una /64 nueva');
select is((select count(*) from privado.demo_corridas_ip where ip_hash = 'ip-3'), 0::bigint, 'y no le cuenta la corrida a esa /64 (ni guarda su huella)');
select is((select count(*) from privado.demo_rondas where jugador = 'r3'), 0::bigint, 'ni crea la ronda');
select is(public.demo_servir('r4', 'reto', 0, 'ip-4', 'red-B') ->> 'estado', 'ok', 'otra red cuenta aparte');
select is(public.demo_servir('r5', 'reto', 0, 'ip-5') ->> 'estado', 'ok', 'sin red (IPv4) solo cuenta la huella de IP');
select is(public.demo_servir('r1', 'reto', 0, 'ip-1', 'red-A') ->> 'estado', 'ok', 'recargar la corrida en curso no cuenta otra vez');
select is((select corridas from privado.demo_corridas_ip where ip_hash = 'red-A'), 2, 'la red A lleva 2 corridas');
select is((select array_agg(huella_n order by jugador) from privado.demo_rondas where jugador in ('r1', 'r2')), array[1, 1], 'huella_n sigue siendo el número de corrida de la huella de IP, no de la red');
select isnt(public.demo_servir('r3', 'libre', 0, 'ip-3', 'red-A') ->> 'estado', 'tope', 'Free play no cuenta para el tope de la red');
update privado.demo_config set valor = 0 where clave = 'tope_corridas_red';
select is(public.demo_servir('r3', 'reto', 0, 'ip-3', 'red-A') ->> 'estado', 'ok', 'con tope de red 0 no hay tope');

-- Techo global: van 5 corridas empezadas en esta hora (r1, r2, r4, r5 y r3).
select is((select cuenta from privado.demo_limite where ip_hash = 'global|corridas'), 5, 'el contador global de la hora lleva las 5 corridas empezadas');
update privado.demo_config set valor = 5 where clave = 'tope_corridas_hora';
select is(public.demo_servir('r6', 'reto', 0, 'ip-6', 'red-C') ->> 'estado', 'lleno', 'al llegar al techo de la hora, una corrida nueva recibe "lleno"');
select is((select count(*) from privado.demo_corridas_ip where ip_hash in ('ip-6', 'red-C')), 0::bigint, 'sin tocar las huellas');
select is(public.demo_servir('r1', 'reto', 0, 'ip-1', 'red-A') ->> 'estado', 'ok', 'quien ya empezó su corrida la sigue');
select isnt(public.demo_servir('r6', 'libre', 0, 'ip-6', 'red-C') ->> 'estado', 'lleno', 'y Free play sigue abierto');
update privado.demo_config set valor = 0 where clave = 'tope_corridas_hora';
select is(public.demo_servir('r6', 'reto', 0, 'ip-6', 'red-C') ->> 'estado', 'ok', 'con techo 0 no hay techo');

-- ─── Apodo: solo después de una corrida de Ranked completa ───────────────────────────────────────────────────────────
-- r1 contesta las 10 de hoy; r2 se queda en 9; r7 solo juega Free.
do $$
declare x jsonb;
begin
  for i in 1 .. 10 loop
    x := public.demo_servir('r1', 'reto', 0, 'ip-1', 'red-A');
    perform public.demo_responder((x ->> 'ronda')::uuid, 'r1', 'real', 0);
    if i < 10 then
      x := public.demo_servir('r2', 'reto', 0, 'ip-2', 'red-A');
      perform public.demo_responder((x ->> 'ronda')::uuid, 'r2', 'real', 0);
    end if;
  end loop;
  x := public.demo_servir('r7', 'libre', 0, 'ip-7');
  perform public.demo_responder((x ->> 'ronda')::uuid, 'r7', 'real', 0);
end $$;
select is(public.demo_apodo('r7', 'SoloFree'), 'sin-rondas', 'con solo respuestas de Free no se puede poner apodo');
select is(public.demo_apodo('r2', 'Nueve'), 'sin-rondas', 'con 9 de 10 de Ranked todavía no');
select is(public.demo_apodo('r1', 'Diez'), 'ok', 'con la corrida de Ranked completa sí');

-- ─── Borrar datos a pedido ───────────────────────────────────────────────────────────────────────────────────────────
-- El hash es el mismo que calcula la Edge Function (vector fijo, igual al de su prueba en stunks-bolsa).
insert into privado.demo_rondas (jugador, ventana_id, modo, n)
  select '74c07cdf1c69b633e9fab341b7ec2a7e92023032946119d8acc3cc1a68e842f8', id, 'libre', 1 from privado.demo_ventanas where reto_dia is null limit 3;
insert into privado.demo_apodos (jugador, apodo) values ('74c07cdf1c69b633e9fab341b7ec2a7e92023032946119d8acc3cc1a68e842f8', 'Borrame');
select is(
  public.demo_borrar_jugador('3f2a9d1c-8b7e-4c55-9a0e-1d2c3b4a5f60', 'otra-sal-que-no-es-0123456789abcdef0123456789'),
  '{"rondas": 0, "apodos": 0}'::jsonb,
  'con otra sal no encuentra nada y no borra nada'
);
select is(
  public.demo_borrar_jugador(' 3F2A9D1C-8B7E-4C55-9A0E-1D2C3B4A5F60 ', 'sal-de-prueba-0123456789abcdef0123456789'),
  '{"rondas": 3, "apodos": 1}'::jsonb,
  'con el identificador original (en mayúsculas y con espacios alrededor) y la sal borra sus respuestas y su apodo'
);
select is((select count(*) from privado.demo_rondas where jugador like '74c07cdf%') + (select count(*) from privado.demo_apodos where apodo = 'Borrame'), 0::bigint, 'no queda nada suyo');
select is((select count(*) from privado.demo_rondas where jugador = 'r1'), 10::bigint, 'y lo de los demás sigue');
select is(public.demo_borrar_jugador('no-es-uuid', 'sal-de-prueba-0123456789abcdef0123456789'), '{"error": "identificador"}'::jsonb, 'un identificador mal formado no lanza error: lo dice');
select is(public.demo_borrar_jugador('3f2a9d1c-8b7e-4c55-9a0e-1d2c3b4a5f60', 'corta'), '{"error": "sal"}'::jsonb, 'una sal demasiado corta tampoco');
select is(public.demo_quitar_apodo(' DIEZ '), 1, 'quitar un apodo por su texto, sin importar mayúsculas');
select is(public.demo_quitar_apodo('Diez'), 0, 'si ya no está, 0');
select is((select count(*) from privado.demo_rondas where jugador = 'r1'), 10::bigint, 'quitar el apodo no borra las respuestas');

-- ─── La ronda es solo de precio: el volumen no sale ──────────────────────────────────────────────────────────────────
-- Un grupo aparte con velas completas (y un dato de más por vela, `k`, que tampoco debe salir). Estas pruebas fallan si la
-- respuesta de demo_servir trae el volumen o cualquier clave que no sea o, h, l, c.
update privado.demo_grupos set activo = false;
insert into privado.demo_grupos (grupo, inicia, activo) values ('precio', (now() at time zone 'America/New_York')::date, true);
insert into privado.demo_ventanas (id, grupo, fuente, par, reto_dia, reto_pos, origen, velas)
  select gen_random_uuid(), 'precio', case when i < 5 then 'real' else 'stunks' end, i + 1, 0, i, 'o',
    '{"o": [0, 0.01], "h": [0.02, 0.03], "l": [-0.01, 0], "c": [0.01, 0.02], "v": [0.8, 1.2], "k": [7, 9]}'::jsonb
  from generate_series(0, 9) i;
insert into privado.demo_ventanas (id, grupo, fuente, par, origen, velas)
  select gen_random_uuid(), 'precio', 'stunks', 100 + i, 'o',
    '{"o": [0, 0.01], "h": [0.02, 0.03], "l": [-0.01, 0], "c": [0.01, 0.02], "v": [0.8, 1.2], "k": [7, 9]}'::jsonb
  from generate_series(1, 20) i;

select is((select valor from privado.demo_config where clave = 'mandar_volumen'), 0, 'mandar_volumen viene en 0: la ronda es solo de precio');
select is(
  (select array_agg(k order by k) from jsonb_object_keys(public.demo_servir('v1', 'reto', 0, 'ip-v1') -> 'velas') k),
  array['c', 'h', 'l', 'o'],
  'Ranked: de cada vela salen solo apertura, máximo, mínimo y cierre'
);
select is(
  (select array_agg(k order by k) from jsonb_object_keys(public.demo_servir('v1', 'libre', 0, 'ip-v1') -> 'velas') k),
  array['c', 'h', 'l', 'o'],
  'Free play: lo mismo'
);
select is(public.demo_servir('v1', 'reto', 0, 'ip-v1') -> 'velas' -> 'c', '[0.01, 0.02]'::jsonb, 'los precios salen tal cual están guardados');
select ok(public.demo_servir('v1', 'reto', 0, 'ip-v1')::text !~ '0\.8|1\.2', 'Ranked: ningún número del volumen aparece en la respuesta');
select ok(public.demo_servir('v1', 'libre', 0, 'ip-v1')::text !~ '0\.8|1\.2', 'Free play: tampoco');
select is(
  (select array_agg(k order by k) from jsonb_object_keys(public.demo_servir('v1', 'reto', 0, 'ip-v1')) k),
  array['de', 'espera_ms', 'estado', 'n', 'ronda', 'velas'],
  'y la respuesta no trae ningún otro campo'
);
select is((select count(*) from privado.demo_ventanas where grupo = 'precio' and velas ? 'v'), 30::bigint, 'el volumen sigue guardado en la base: no se borra');

-- Reversible: con el parámetro en 1 vuelve a salir (otra ronda, nunca a media ronda), y lo que no es de las velas sigue sin salir.
update privado.demo_config set valor = 1 where clave = 'mandar_volumen';
select is(
  (select array_agg(k order by k) from jsonb_object_keys(public.demo_servir('v1', 'reto', 0, 'ip-v1') -> 'velas') k),
  array['c', 'h', 'l', 'o', 'v'],
  'con mandar_volumen = 1 la respuesta lleva también el volumen'
);
select is(public.demo_servir('v1', 'libre', 0, 'ip-v1') -> 'velas' -> 'v', '[0.8, 1.2]'::jsonb, 'tal cual está guardado');
delete from privado.demo_config where clave = 'mandar_volumen';
select is(
  (select array_agg(k order by k) from jsonb_object_keys(public.demo_servir('v1', 'reto', 0, 'ip-v1') -> 'velas') k),
  array['c', 'h', 'l', 'o'],
  'si el parámetro falta, tampoco sale: lo seguro es no mandarlo'
);
select is(
  (select array_agg(k order by k) from jsonb_object_keys(public.demo_servir('v2', 'libre', 0, 'ip-v2') -> 'velas') k),
  array['c', 'h', 'l', 'o'],
  'ni en Free play'
);

select * from finish();
rollback;
