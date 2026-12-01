# 0014 · Demo "Real or Stunks?" con velas de un libro de órdenes en una cadena pública

**Estado:** vigente · **Fecha:** 2026-11-23 · **Cambia:** de la [0010](0010-bolsa-de-stunks.md), la frase "no hay demo con datos de exchanges"; de la [0006](0006-web-sin-datos-reales.md), que la web no muestre datos reales

## Contexto

La meta de la Bolsa de Stunks es que un mercado inventado no se distinga de uno real. La mejor forma de mostrarlo es un juego: unas horas de velas, una ventana real y otra de la Bolsa, y quien juega adivina cuál es cuál. Si los aciertos quedan cerca de 50%, el mercado inventado se comporta como uno real.

Para que cualquiera pueda jugar hace falta una contraparte real que se pueda mostrar. El NQ no se puede ([0001](0001-nq-cerrado.md)) y los exchanges centralizados prohíben usar sus datos en una app como esta ([0002](0002-fuentes-cripto.md)). Un intercambio descentralizado con libro de órdenes que corre en una cadena pública publica sus velas y sus operaciones sin cuenta ni llave.

## Decisión

- La demo muestra solo cripto: ventanas de 60 velas de 5 minutos (cinco horas) de ETH de un libro de órdenes en una cadena pública, contra ventanas de Ethereal (ETR), el mercado inventado de la Bolsa. El ETH real es de 2024 (enero a agosto y noviembre, los meses en que ese libro tuvo flujo suficiente), no de hoy. Un creador de mercado automático (AMM) se descartó: su precio avanza a escalones y las velas reales casi no tienen mechas, así que se nota a simple vista.
- Las velas reales se arman una vez, fuera del repositorio, a partir de las operaciones públicas de la cadena. Lo que llega al navegador son velas derivadas: sin fechas, sin niveles de precio (todo relativo a la primera apertura), sin el nombre del intercambio ni del activo en la ventana, y con el volumen en escala relativa. (En la primera ronda el volumen no se manda: ver la nota del 1-dic-2026, al final.)
- Cada ventana real se empareja con una de ETR del mismo año (2024), la misma hora de arranque y la misma clase de día (entre semana o fin de semana). Las dos salen con el mismo formato y por la misma ruta.
- La respuesta se revisa en el servidor: el navegador nunca recibe cuál es cuál antes de contestar, y el tiempo mínimo viendo lo cuenta el servidor.
- La demo pública es la prueba: se abre como experimento y la página muestra el porcentaje de aciertos de todos (solo respuestas con el tiempo mínimo cumplido). Si queda fuera de 40% a 60%, no es una falla de la demo sino el resultado, y se publica tal cual. La prueba privada de 100 respuestas del dueño del proyecto dejó de ser la puerta (decisión del 23-nov-2026).
- No hay datos del NQ, del CME ni de ningún exchange centralizado en la demo, en el repositorio ni en la web. No hay premios.
- Juego abierto, sin cuenta ni correo, con apodo. La IP no se guarda en claro: solo un hash para el límite de uso.

## Consecuencias

- La frase "no hay demo con datos de exchanges" de la 0010 queda así: no hay demo con datos de exchanges centralizados; la única demo usa operaciones públicas de una cadena, derivadas como se describe arriba. La 0006 sigue para la práctica de la app; la demo es la excepción.
- Las velas reales no se suben al repositorio. Las ventanas de ETR salen del generador, que sigue privado.
- Ajustar ETR para acercarlo a ETH solo se hace con cifras públicas, y la prueba privada usa un periodo distinto al que sirvió de diagnóstico.
- La demo no obliga a congelar la v1: sus ventanas son un grupo fijo prearmado, no días publicados.
- La interfaz de la demo y su revisión de respuestas se construyen cada una en su propio cambio.

## Nota del 1-dic-2026: la primera ronda es solo de precio

La primera ronda (la que abre el 3-dic-2026) evalúa solo el comportamiento del precio.

- **Qué cambia.** El servidor no manda el volumen al navegador, ni en Ranked ni en Free Play. De cada vela salen apertura, máximo, mínimo y cierre, y nada más. La gráfica no tiene barras de volumen y "Volume" deja de ser una opción en "What gave it away?". El volumen sigue guardado en la base.
- **Por qué.** Antes de abrir se midió qué tanto separa las dos fuentes una regresión logística sencilla, ajustada con las ventanas de la ronda y calificada con 400 ventanas que no vio. Con el volumen acierta 94.8 %. Solo con el precio acierta 74.5 % con tres medidas y 82.3 % con ocho. Como referencia, esas mismas tres medidas de precio separan dos periodos de 2024 del propio ETH real con 68.7 %.
- **Qué significa.** El volumen del mercado inventado todavía delata a simple vista. Se dice en la página y se deja fuera de esta ronda. El generador no se cambió para esta ronda.
- **Qué no significa.** El resultado de la ronda no dice que las gráficas de Stunks no se distingan de las reales. Habla solo del precio y solo de las gráficas de esta ronda. Con solo el precio, un modelo estadístico ya las separa por encima del azar.
- **Cómo se fija.** Es el parámetro `mandar_volumen` de `privado.demo_config`, que viene en 0. Se fija antes de activar el grupo y no se cambia a media ronda: con otro valor es otra ronda.
