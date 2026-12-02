# Cambios

Formato de [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/); versiones con [SemVer](https://semver.org/lang/es/).

## [Sin publicar]

### Agregado

- Decisión 0014: la demo "Real or Stunks?" mostrará velas derivadas de un libro de órdenes en una cadena pública contra las de Ethereal, con las respuestas revisadas en el servidor y una prueba privada antes de abrirla.
- La bolsa se entregará por tramos de 30 minutos, con su libro de órdenes en los futuros, y el límite por cuenta pasa a 3,000 tramos por hora (decisión 0013).
- Formato del libro de órdenes de la bolsa LIB1 (`src/bolsa/libro.ts`): fotos de los mejores 10 niveles de compra y de venta, cada una con solo lo que cambió, y la escalera del DOM en cualquier momento. Prepara el DOM de la F3.
- Calendario de noticias de la bolsa (`src/bolsa/noticias.ts`): fechas y horas reales de empleo, inflación y tasa de EE.UU., inventarios de petróleo, tasa europea e inflación de la zona euro, de 2018 a 2027, con nombres de parodia. Los resultados son inventados.
- Bolsa de Stunks, primeras piezas (`src/bolsa/`, con licencia MIT): formato de operaciones OPR1, ficha de contrato de los 12 mercados y calendario de sesiones con hora de Nueva York y feriados.
- Constructor de velas de la bolsa de Stunks: de tiempo (1 s a 1 h), de sesión, de ticks, de volumen (la operación no se parte, como en el juego) y de rango, iguales en vivo y con el histórico.
- Versión web para Cloudflare Pages: la práctica corre con un mercado de mentira y un aviso, mientras llega la bolsa de Stunks.
- Publicación en https://stunks.pages.dev: `main` se publica sola y cada PR tiene su vista previa. Con esto queda lista la F0.
- Dirección propia: https://stunks.app.
- Cuentas: entrar con Google o con un link al correo, sin contraseñas; elegir apodo, salir y borrar la cuenta con todo lo suyo.
- Avisos de privacidad (https://stunks.app/privacidad) y de grabación (https://stunks.app/grabacion), en español e inglés. Para usar la cuenta hay que aceptarlos; contacto en contacto@stunks.app.
- Contador de visitas de Cloudflare, sin cookies.

### Cambiado

- Formato de operaciones OPR2: cada archivo lleva las noticias de su día (lo que se esperaba y el dato anterior, y lo que salió solo si ya se publicó al final del tramo). El lector sigue aceptando OPR1.
- El público principal es EE.UU. ([decisión 0012](docs/decisiones/0012-publico-eeuu.md)): la app arranca en inglés salvo que el navegador esté en español, y el README va en inglés.
- Mercados con nombres nuevos, iguales en los dos idiomas: Substandard & Poor's 500 (SP), Flea 2000 (FL), West Texas Intermediocre (WT), Fool's Gold (FG), Ethereal, Solami (SLMI) y Fidocoin (FIDO). El Ewro (EW, con micro MEW) reemplaza al Peso.
- Cada mercado tiene un id interno fijo (B01 a B12); el encabezado de OPR1 guarda ese id, así un mercado se puede renombrar sin cambiar sus días.
- Aviso de privacidad versión 2026-12-02: nombra a la persona responsable y a la Secretaría Anticorrupción y Buen Gobierno como autoridad, y agrega la sección 9 sobre la demo "Real or Stunks?" (qué se guarda en el navegador y en la base, la IP, investigación, plazos y cómo pedir el borrado). La demo enlaza al aviso junto a los botones y muestra el identificador del navegador en "Your data". La app lo vuelve a pedir.
- La primera ronda de "Real or Stunks?" es solo de precio: el servidor no manda el volumen de las velas, la gráfica no tiene barras de volumen y la página lo dice (nota del 1-dic-2026 en la decisión 0014).
- Aviso de privacidad versión 2026-11-10: dice que se cuenta cuántos días de la bolsa pide cada cuenta por hora (límite de 120) y que ese conteo se borra al día siguiente. La app lo vuelve a pedir.
- Las cuentas ya no tienen chat ni piden acceso al NQ: el NQ queda solo para el administrador. Los avisos de privacidad y de grabación cambian de versión y la app los vuelve a pedir; el de grabación dice que llega con el Reto diario.
- La web publicada ya no muestra la prueba técnica ni puede pedir datos a Kraken o Coinbase; en local sigue igual.
- Toda la app cambia de idioma con el botón ES/EN, también la práctica: textos, avisos, fechas y lo que se dibuja en las gráficas. Sin elección guardada, arranca en el idioma del navegador.

## [0.1.0] · 2026-11-06

### Agregado

- Práctica local con datos del NQ (`practicar.bat`): replay de 1x a 100x desde la reapertura, la apertura de NY o cualquier hora; gráficas de 2500 y 250 de volumen; día al azar y modo a ciegas.
- Órdenes de compra y venta con stop y objetivo, cierre a mano, PnL en vivo y marcador contra la jugada al revés.
- Motor de llenados idéntico al del juego (3,000 de 3,000 jugadas iguales).
- Diario de jugadas en el navegador.
- Base profesional: Biome, pruebas con Vitest y Playwright, revisión automática en GitHub Actions, Dependabot, plantillas de PR e issues, licencia AGPL y decisiones escritas.

### Cambiado

- El nombre de la app pasó de Edge or Luck a Stunks.

## [0.0.1] · 2026-11-05

### Agregado

- Fase 0: prueba técnica que baja un día completo de trades de Kraken (218,259 trades en 3 min 50 s) y las velas de 1 minuto de Coinbase desde el navegador.
