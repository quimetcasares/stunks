-- Demo "Real or Stunks?": Free Play no puede revelar el Ranked del día. Free Play contesta al instante qué era cada gráfica,
-- así que nunca debe servir una ventana del Ranked de hoy ni de un día que todavía no llega, ni una de un día pasado que
-- todavía se pueda contestar en Ranked. Aquí un jugador agota Free Play (pide hasta que ya no hay más) en varios días de la
-- ronda y se mira el conjunto completo de lo que recibió.
-- Corre con `npm run db:probar` (Supabase local); todo se deshace al terminar.
begin;
create extension if not exists pgtap with schema extensions;
select plan(42);

-- Un grupo con la forma del real: 30 días de Ranked de 10 ventanas y 100 de reserva, 200 parejas.
update privado.demo_grupos set activo = false;
insert into privado.demo_grupos (grupo, inicia, activo)
  values ('prueba', (now() at time zone 'America/New_York')::date, true);
insert into privado.demo_ventanas (id, grupo, fuente, par, reto_dia, reto_pos, origen, velas)
select gen_random_uuid(), 'prueba', f.fuente, i + 1,
       case when f.fuente = 'real' and i < 150 then i / 5 when f.fuente = 'stunks' and i >= 5 and i < 155 then (i - 5) / 5 end,
       case when f.fuente = 'real' and i < 150 then i % 5 when f.fuente = 'stunks' and i >= 5 and i < 155 then 5 + (i - 5) % 5 end,
       'origen ' || f.fuente || i,
       '{"o": [0], "h": [0.1], "l": [-0.1], "c": [0.05], "v": [1]}'::jsonb
from generate_series(0, 199) i, (values ('real'), ('stunks')) as f (fuente);

create temp table servidas (dia integer, jugador text, ventana uuid, era text, llaves text);

-- Pone la ronda en su día `p_dia` para Free Play (0 = primer día de Ranked; negativo = todavía no empieza) y hace que el
-- jugador pida Free Play y conteste hasta que no quede nada. Guarda cada ventana recibida, lo que la respuesta dijo que era y
-- las llaves de la respuesta de /ronda. El día de Free Play es el "día cerrado" (media hora detrás de la medianoche de Nueva
-- York): fuera de esa media hora coincide con el día de Ranked; dentro de ella Ranked ya va un día adelante, y por eso las
-- pruebas de abajo calculan el día de Ranked en vez de suponerlo.
create function pg_temp.agotar(p_jugador text, p_dia integer) returns integer
language plpgsql as $$
declare
  r jsonb;
  resp jsonb;
  n integer := 0;
begin
  update privado.demo_grupos set inicia = privado.demo_dia_cerrado() - p_dia where activo;
  loop
    r := public.demo_servir(p_jugador, 'libre', 0, 'ip-' || p_jugador);
    exit when r ->> 'estado' <> 'ok';
    resp := public.demo_responder((r ->> 'ronda')::uuid, p_jugador, 'real', 0);
    insert into servidas
      select p_dia, p_jugador, x.ventana_id, resp ->> 'era', (select string_agg(k, ',' order by k) from jsonb_object_keys(r) k)
      from privado.demo_rondas x where x.ronda = (r ->> 'ronda')::uuid;
    n := n + 1;
    if n > 500 then raise exception 'Free Play no se agota'; end if;
  end loop;
  if r ->> 'estado' <> 'agotado' then raise exception 'terminó con %', r ->> 'estado'; end if;
  return n;
end $$;
create function pg_temp.dia_de_ranked() returns integer language sql as $$
  select (now() at time zone 'America/New_York')::date - (select inicia from privado.demo_grupos where activo);
$$;

-- ─── Antes de que empiece Ranked (el grupo ya está activo): solo la reserva ──────────────────────────────────────────
select is(pg_temp.agotar('antes', -2), 100, 'dos días antes de empezar, Free Play tiene 100 ventanas y se agota');
select is((select count(*) from servidas s join privado.demo_ventanas w on w.id = s.ventana where s.dia = -2 and w.reto_dia is not null), 0::bigint, 'ninguna es de Ranked');
select is(public.demo_servir('antes', 'reto', 0) ->> 'estado', 'sin-reto', 'y Ranked todavía no sirve nada');

-- ─── Primer día: las 10 de hoy y las de los 29 días que faltan no salen en Free Play ──────────────────────────────────
select is(pg_temp.agotar('dia0', 0), 100, 'el primer día, Free Play sigue teniendo solo las 100 de reserva');
select is((select count(*) from servidas s join privado.demo_ventanas w on w.id = s.ventana where s.dia = 0 and w.reto_dia is not null), 0::bigint, 'ninguna del Ranked de hoy ni de los días que faltan');

-- ─── Día 3: entran las de los días ya cerrados (0, 1 y 2), nunca las de hoy ni las de después ────────────────────────
select is(pg_temp.agotar('dia3', 3), 130, 'el día 3, Free Play tiene las 100 de reserva y las 30 de los tres días ya cerrados');
select is((select count(*) from servidas s join privado.demo_ventanas w on w.id = s.ventana where s.dia = 3 and w.reto_dia = 3), 0::bigint, 'ninguna del día 3');
select is((select count(*) from servidas s join privado.demo_ventanas w on w.id = s.ventana where s.dia = 3 and w.reto_dia > 3), 0::bigint, 'ninguna de un día futuro');
select is((select count(distinct w.id) from servidas s join privado.demo_ventanas w on w.id = s.ventana where s.dia = 3 and w.reto_dia < 3), 30::bigint, 'las 30 de los días pasados sí entran a Free Play');
select is((select count(distinct ventana) from servidas where dia = 3), 130::bigint, 'sin repetir ninguna');

-- El mismo día, Ranked sirve justo las 10 de su día, y ninguna de ellas salió en Free Play (a nadie, en ningún día anterior).
do $$
declare r jsonb;
begin
  for i in 1..10 loop
    r := public.demo_servir('ranked3', 'reto', 0, 'ip-ranked3');
    perform public.demo_responder((r ->> 'ronda')::uuid, 'ranked3', 'real', 0);
  end loop;
end $$;
select is(
  (select array_agg(distinct w.reto_dia) from privado.demo_rondas x join privado.demo_ventanas w on w.id = x.ventana_id where x.jugador = 'ranked3'),
  array[pg_temp.dia_de_ranked()], 'Ranked sirve solo ventanas de su día'
);
select ok(pg_temp.dia_de_ranked() >= 3, 'que nunca va detrás del día de Free Play');
select is((select count(*) from privado.demo_rondas where jugador = 'ranked3' and modo = 'reto'), 10::bigint, 'las 10');
select is(
  (select count(*) from privado.demo_rondas x join servidas s on s.ventana = x.ventana_id where x.jugador = 'ranked3'),
  0::bigint, 'y ninguna de esas 10 se sirvió en Free Play, ni hoy ni en los días anteriores'
);
-- Quien ya jugó el Ranked de hoy tampoco recibe en Free Play las de hoy que le faltaran, ni las de mañana.
select is(pg_temp.agotar('ranked3', 3), 130, 'después de su Ranked, ese jugador tiene las mismas 130 en Free Play');
select is((select count(*) from servidas s join privado.demo_ventanas w on w.id = s.ventana where s.jugador = 'ranked3' and w.reto_dia >= 3), 0::bigint, 'y ninguna de hoy ni de después');

-- ─── Último día y día siguiente ───────────────────────────────────────────────────────────────────────────────────────
select is(pg_temp.agotar('dia29', 29), 390, 'el último día (29), Free Play tiene todo menos las 10 de ese día');
select is((select count(*) from servidas s join privado.demo_ventanas w on w.id = s.ventana where s.dia = 29 and w.reto_dia = 29), 0::bigint, 'ninguna de ese día');
select is(pg_temp.agotar('dia30', 30), 400, 'cuando la ronda de Ranked ya terminó, Free Play tiene las 400');

-- ─── Lo que Free Play dice es la verdad de ESA ventana, y nada sirve para atar una ventana con otra ──────────────────
select is((select count(*) from servidas s join privado.demo_ventanas w on w.id = s.ventana where s.era is distinct from w.fuente), 0::bigint, 'Free Play revela la fuente de la ventana que sirvió (por eso no puede servir las de Ranked)');
select is((select count(distinct llaves) from servidas), 1::bigint, 'todas las respuestas de /ronda de Free Play traen las mismas llaves');
select is((select min(llaves) from servidas), 'de,espera_ms,estado,n,ronda,velas', 'y son solo estas: ni id de ventana, ni pareja, ni día, ni grupo, ni origen');
select is((select count(*) from privado.demo_rondas x join privado.demo_ventanas w on w.id::text = x.ronda::text), 0::bigint, 'el id de una ronda nunca es el id de una ventana');
select is(
  (select count(*) from privado.demo_rondas a join privado.demo_rondas b on a.ventana_id = b.ventana_id and a.jugador < b.jugador
     where a.ronda = b.ronda or left(a.ronda::text, 8) = left(b.ronda::text, 8)),
  0::bigint, 'la misma ventana servida a dos jugadores lleva ids de ronda distintos, sin un prefijo en común que las delate'
);

-- ─── La medianoche: lo que Free Play ya revela no se puede contestar en Ranked ────────────────────────────────────────
-- El "día cerrado" va media hora detrás de la medianoche de Nueva York, en invierno y en verano.
select is(privado.demo_dia_cerrado('2026-12-04 04:59:00+00'), date '2026-12-03', '23:59 de Nueva York: sigue siendo el día 3');
select is(privado.demo_dia_cerrado('2026-12-04 05:10:00+00'), date '2026-12-03', '00:10 del día 4: el día 3 sigue abierto (media hora de gracia)');
select is(privado.demo_dia_cerrado('2026-12-04 05:29:59+00'), date '2026-12-03', '00:29:59: todavía');
select is(privado.demo_dia_cerrado('2026-12-04 05:30:00+00'), date '2026-12-04', '00:30: el día 3 queda cerrado');
select is(privado.demo_dia_cerrado('2026-07-01 04:20:00+00'), date '2026-06-30', 'en horario de verano, 00:20 de Nueva York sigue siendo el día anterior');
select is(privado.demo_dia_cerrado('2026-07-01 04:30:00+00'), date '2026-07-01', 'y a las 00:30 ya cambió');
set local role authenticated;
select throws_ok($$select privado.demo_dia_cerrado()$$, '42501', null, 'una cuenta no usa esa función');
reset role;

-- Un jugador contesta 9 de Ranked y deja la décima servida sin contestar.
update privado.demo_grupos set inicia = (now() at time zone 'America/New_York')::date - 5 where activo;
do $$
declare r jsonb;
begin
  for i in 1..9 loop
    r := public.demo_servir('tarde', 'reto', 0, 'ip-tarde');
    perform public.demo_responder((r ->> 'ronda')::uuid, 'tarde', 'real', 0);
  end loop;
  perform public.demo_servir('tarde', 'reto', 0, 'ip-tarde');
end $$;
select is((select count(*) from privado.demo_rondas where jugador = 'tarde' and respondida_en is null), 1::bigint, 'queda una gráfica de Ranked servida sin contestar');
-- Mientras su día no esté cerrado, se puede contestar (aunque ya haya pasado la medianoche: es la media hora de gracia).
update privado.demo_rondas set reto_fecha = privado.demo_dia_cerrado() where jugador = 'tarde';
select is(
  (select count(*) from privado.demo_rondas where jugador = 'tarde' and respondida_en is null and reto_fecha >= privado.demo_dia_cerrado()),
  1::bigint, 'con su día todavía abierto, la gráfica pendiente sigue siendo contestable'
);
-- Su día ya cerró (pasó la media hora): esa gráfica ya no se contesta, y la corrida se queda en 9.
update privado.demo_rondas set reto_fecha = privado.demo_dia_cerrado() - 1 where jugador = 'tarde';
select is(
  public.demo_responder((select ronda from privado.demo_rondas where jugador = 'tarde' and respondida_en is null), 'tarde', 'real', 0) ->> 'estado',
  'no-existe', 'cerrado su día, la respuesta a esa gráfica de Ranked ya no se acepta'
);
select is((select count(*) from privado.demo_rondas where jugador = 'tarde' and respondida_en is not null), 9::bigint, 'la corrida se queda en 9: no se completa con una respuesta tardía');
select is((select count(*) from privado.demo_rondas where jugador = 'tarde' and respondida_en is null and dijo is null and acerto is null), 1::bigint, 'y la gráfica queda sin tocar');
-- Y es justo desde ese momento que las gráficas de ese día salen en Free Play: el mismo reloj para las dos cosas.
update privado.demo_grupos set inicia = privado.demo_dia_cerrado() - 6 where activo;
select is(
  (select count(*) from privado.demo_ventanas w where w.grupo = 'prueba' and w.reto_dia = 5),
  10::bigint, 'el día 5 de la ronda tiene sus 10 gráficas'
);
select is(pg_temp.agotar('despues', 6), 160, 'cerrado el día 5, sus 10 gráficas entran a Free Play (100 de reserva y 60 de los días 0 a 5)');
-- De vuelta: con el día abierto, la pendiente sí se contesta (la décima completa la corrida y revela las 10).
update privado.demo_rondas set reto_fecha = privado.demo_dia_cerrado() where jugador = 'tarde';
select is(
  jsonb_array_length(public.demo_responder((select ronda from privado.demo_rondas where jugador = 'tarde' and respondida_en is null), 'tarde', 'real', 0) -> 'revelacion'),
  10, 'con su día abierto, la décima sí se acepta y completa la corrida'
);

-- En Ranked, contestar no dice qué era (hasta la décima), y el marcador no trae nada por ventana.
update privado.demo_grupos set inicia = (now() at time zone 'America/New_York')::date - 7 where activo;
select ok(
  not (public.demo_responder((public.demo_servir('ranked7', 'reto', 0, 'ip-ranked7') ->> 'ronda')::uuid, 'ranked7', 'real', 0) ?| array['era', 'acerto']),
  'en Ranked la respuesta no dice qué era ni si acertó'
);
select is(
  (select count(*) from privado.demo_ventanas w where public.demo_agregado('ranked3')::text like '%' || w.id::text || '%'),
  0::bigint, 'el marcador (/agregado) no trae el id de ninguna ventana'
);
select ok(
  public.demo_agregado('ranked3')::text !~ '"(ventana|ventana_id|fuente|par|reto_dia|reto_pos|origen|velas|era)"',
  'ni ninguna llave por ventana (fuente, pareja, día, origen, velas)'
);

select * from finish();
rollback;
