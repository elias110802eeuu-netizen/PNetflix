# PNetflix: contexto del proyecto

Léelo antes de tocar nada. Resume qué es la app, qué se decidió, qué está hecho
y qué falta. Actualízalo al terminar cada tarea.

## Qué es

App para ver películas, series, anime y TV en vivo en iPhone y Mac (el código
también sirve para Android, Windows y Linux). Hecha en Flutter. Es un fork de
[PlayTorrioMov](https://github.com/MediaHub-Org/PlayTorrioMov), que viene de
PlayTorrio V3, de Ayman. Licencia GPL-3.0: hay que mantener la licencia y los créditos.

## Cómo funciona

- **Catálogo** (portadas, fichas y buscador): lo ponen los addons de catálogo.
  Viene uno de fábrica, Cinemeta. Nadie sube películas a mano.
- **Reproducción:** la ponen los addons de fuentes compatibles con Stremio que
  instale el usuario en Ajustes → Addons. Una película puede verse en el
  catálogo aunque ningún addon instalado la tenga para reproducir.
- **TV en vivo:** `scripts/canales.py` reúne los canales abiertos, los prueba y
  prepara su guía cada 4 horas (`canales.yml`); la app lee el resultado de la rama
  `guia`. Las listas M3U y cuentas Xtream del usuario siguen, en el botón de la antena.

## Decisiones tomadas (no deshacer)

1. **Sin extractores de webs.** Se quitaron y no se vuelven a añadir ni se
   convierten en addons. De fábrica solo viene un addon de fuentes: «Public
   Domain Movies», cine de dominio público de Stremio, para poder probar. Se
   instala una vez; si el usuario lo quita, no vuelve. Reproduce por P2P.
2. **Sin cuentas IPTV ajenas.** Se quitó la función que recogía accesos
   publicados en Reddit y en una base externa.
3. **El actualizador mira solo este repositorio**, nunca el de la app original:
   lo dice `--dart-define=UPDATE_REPO=dueño/repositorio` (`android.yml`).
4. **Idioma principal: español.** Todo texto visible va en los cuatro archivos
   de `lib/l10n/` (en, es, pt, ar).
5. **Buscador inteligente** (`smart_search.dart`): el catálogo ya entiende
   español, inglés y erratas. La app añade las sagas: busca también sin el
   número y por el nombre de la saga, y ordena. «Shrek 2» pone esa primero y
   luego las demás; «los juegos del hambre» empieza por la original.
6. **Estrenos por fecha de salida real**, nunca por cuándo los añadió un addon.
7. **Flujo TV no es modelo ni fuente.** No se copian sus enlaces, su código ni
   su diseño.
8. **iPhone y Android van a la par**: cada versión sale para los dos, con el
   mismo número y los mismos cambios. Excepciones: el reescalador (solo teles
   Android) y el botón de actualizar (en iPhone, Apple no deja que una app se
   instale sola; se hace desde el Mac con `instalar/`).

## Hecho

- [x] Fuentes solo por addons, también en anime (por identificador de Kitsu).
- [x] Nombre PNetflix e identificador `com.pnetflix.app`.
- [x] Buscador corregido: títulos en español, con o sin tildes, y búsqueda en
      películas, series y anime desde cualquier sección. 24 títulos de prueba
      en `test/search_films_network_test.dart`.
- [x] Listas de TV guardadas en archivos: iOS no admite más de 4 MB en preferencias.
- [x] Textos que quedaban en inglés en portada, buscador, reproductor y TV.
- [x] Pantalla de gustos en el primer arranque: 64 títulos famosos, mínimo 3, se
      puede omitir y se repite en Ajustes → Mis gustos.
- [x] «Para ti», primer carrusel de Películas y Series, según lo elegido, lo que
      se ve y los favoritos. Los gustos se guardan solo en el dispositivo.
- [x] Sección Streaming: Netflix, Prime Video, Disney+, HBO Max, Apple TV+,
      Hulu y Paramount+, con buscador propio. Los datos salen del addon público «Streaming Catalogs», unos
      100 títulos de cine y 100 de series por servicio. Nombres en texto, no logos.
- [x] La portada abre arriba del todo (antes se saltaba el banner).
- [x] Revisión con Gemini: 27 avisos, comprobados uno a uno; corregidos los
      reales (arranque sin red, cuentas Xtream que se borraban sin conexión,
      peticiones que seguían tras salir de la pantalla).
- [x] Búsqueda inteligente: 97 pruebas contra el catálogo real.
- [x] Búsqueda: «prime time» encuentra *Primetime*; las películas viejas que solo
      comparten nombre ya no tapan a la buena; si no hay nada, prueba con menos palabras.
- [x] «Partidos» en TV en vivo (`live_matches.dart`, `scripts/partidos.py`): los
      partidos salen de TheSportsDB y el canal, de nuestra guía. Sin escudos: su
      licencia no está confirmada. El acceso gratis es para desarrollar y probar;
      para una tienda de apps haría falta su plan de pago.
- [x] Segunda revisión con Gemini (15 avisos sobre `44bd3ea`). Corregidos los
      reales. Descartados tras comprobarlos: portugués y árabe fuera del selector
      (así se pidió), menú que no se actualiza (sus secciones son fijas), addons
      duplicados (ya se comprueba por identificador tras la espera) y `setAll` /
      `trackTitles` (listas siempre del mismo largo).
- [x] Banner con los últimos estrenos y etiqueta «Estreno» o «Próximamente».
- [x] Campanita con «Ya se puede ver» y «Próximamente». Comprueba al abrir la app,
      cada 6 horas como mucho; no puede avisar con la app cerrada. Si un addon no
      responde, no cambia nada, para no dar avisos falsos.
- [x] Diseño limpio (opción D, elegida por el usuario): sin barra abajo; pestañas
      Todo, Películas, Series y Streaming arriba; Anime, TV en vivo, Perfil y
      Ajustes en el menú. Oscuro de fábrica. No volver a poner barra inferior.
- [x] Gestos en el reproductor: volumen a la derecha (hasta 250 %) y brillo a la
      izquierda (hasta 200 %), con una pausa al llegar al 100 %. Candado para
      bloquear toques; se quita manteniéndolo pulsado.
- [x] Idioma en Ajustes: inglés de EE. UU., español de España y español latino.
      Cambia la app y también títulos, descripciones y episodios. Los textos son de
      TMDB, sin clave, por el addon público `tmdb.elfhosted.com`; con clave propia
      se consulta TMDB directamente. Solo para mostrar: por dentro se sigue usando
      el nombre en inglés.
- [x] Audio de cada fuente en una línea propia («Latino», «Castellano», «Inglés» o
      «sin indicar»). Va primero el del usuario, también entre las pistas de un
      mismo archivo. Que haya fuente en un idioma depende de los addons.
- [x] Reproducción vista en el simulador con el addon de dominio público. El motor
      del simulador no trae sonido; el del iPhone real sí.
- [x] Ajustes simplificados: nueve filas. Lo técnico (debrid, cuentas, filtros,
      motor de vídeo, filas del inicio, TV, copias en la nube) está en «Avanzado» y
      nada sale en dos sitios. Atajos de teclado, solo en ordenador. Nuevo: apagar
      P2P, elegir avisos, borrar historial y liberar espacio.
- [x] Colchón de precarga a la vista, de 5 a 60 segundos; 30 de fábrica.
- [x] Reanudar: la posición se da al abrir el archivo. Un `seek` justo después de
      `open` se pierde, porque el archivo aún no está cargado.
- [x] Ver en otra pantalla (`lib/services/cast/`):
      - **DLNA** (Smart TV sin Google). iOS no deja preguntar a toda la red sin un
        permiso especial de Apple, así que se pregunta a cada dirección por separado.
      - **AirPlay**, con el reproductor de Apple (`apple/AirPlay.swift`), porque el de
        la app solo podría enviar el sonido. Los `.mkv` se convierten al vuelo a HLS
        (`mkv_hls.dart`), sin recomprimir; el audio debe ser AAC, AC3 o E-AC3.
      - **AirPlay desde Android** (`lib/services/cast/airplay/`): protocolo propio,
        escrito a partir de pyatv (MIT). La primera vez la tele enseña un código. En
        tvOS 26 el antiguo `/play` responde bien y no hace nada: hay que usar la cola
        de reproducción (`insertPlayQueueItem`). Probado contra el receptor de pyatv;
        falta con un Apple TV de verdad. La dirección del móvil sale de
        `HomeNetwork.towards`, nunca de `Socket.address`, que es la del otro lado.
        Los Apple TV se buscan por mDNS: los nuevos responden 403 a `/info`.
        Un Apple TV de verdad aceptaba la conexión y se quedaba cargando: los trozos
        del `.mkv` se leían de mega en mega, más despacio de lo que duran. Si aún
        pasa, el aviso de la app dice hasta dónde llegó (`CastRelay.report`).
      - **Chromecast**, que ya estaba. Si una tele tiene los dos, sale una vez y se
        prueba el otro si el primero falla.
      - **Puente** (`cast_relay.dart`): sirve por la wifi los torrents, las descargas y
        las fuentes con cabeceras. Con él, la app tiene que seguir abierta.
      - Los subtítulos externos no se envían.
- [x] Android: Actions → *Android* → Run workflow, y después
      `scripts/sign_android.sh`. La clave está solo en el ordenador del dueño; sin ella
      no se pueden publicar actualizaciones. El motor de torrents se toma de la versión
      oficial de TorrServer (el plugin lo descarga de un repositorio que ya no existe).
- [x] Actualizar desde la app (Android): el código ya estaba. Mira las versiones de
      `UPDATE_REPO`, que es este repositorio, público desde el 30-12-2026: no hace
      falta ninguna clave. Si vuelve a ser privado, el dueño pega la suya, de solo
      lectura, en Ajustes → Acerca de. **No subir nada personal**: ni claves, ni el
      identificador de Apple, ni rutas del Mac dentro del `.ipa`.
- [x] Reescalador para teles Android (`tv_upscaler.dart`): 2K o 4K según deje la
      tele. Necesita `packages/media_kit_video`, copia con un cambio (`PNETFLIX.md`).
      Medido en el Mac con el mismo motor; falta verlo en una tele real.
- [x] Audio y subtítulos en un solo botón, con dos pestañas.
- [x] TV en vivo por temas, países y calidad (`live_tv.dart`, `live_guide.dart`,
      `live_tv_page.dart`, `live_channels_page.dart`): canales gratis de iptv-org,
      TDTChannels, Pluto TV y Samsung TV Plus, más los de deporte elegidos a mano en
      `assets/listas/deporte_gratis.m3u`. Los de pago reemitidos sin permiso se
      descartan por nombre, servidor y forma de la dirección: no quitar ese filtro.
      Pluto y Samsung pasan por jmp2.uk, que limita las peticiones: no probarlos en masa.
      Cada canal va donde le toca por lo que es, no por lo que mencionan sus programas
      (Inazuma Eleven es dibujos, no fútbol): `python3 scripts/test_canales.py`.
      GitHub apaga los trabajos programados tras 60 días sin cambios en el repositorio.
- [x] Instalador para iPhone (`instalar/`): firma con el Apple ID del usuario.
- [x] Probada en el simulador de iPhone (iOS 27.3).

## En obras (no lo des por fallo)

- **Próximos estrenos lejanos.** El catálogo solo da fechas del año en curso, así
  que a final de año la lista puede salir casi vacía.

## Por hacer

Prioridad: **películas y series**.

### 1. Probar en dispositivos reales
- `.dmg`: generado; la firma es válida, abre y el motor de torrents responde.
  Falta revisar sus pantallas a mano.
- `.ipa`: generado, sin instalar todavía en un iPhone de verdad.
- Enviar a la tele: probado contra una tele DLNA simulada. Falta con una de verdad y
  con AirPlay, que el simulador no tiene.
- Falta comprobar el sonido en un iPhone de verdad.

### 2. Pendiente de decidir
- Icono propio (sigue el de PlayTorrio, con la marca «MOV»).
- «Netflix» es marca registrada: con este nombre, mejor no publicarla.

## Compilar

Flutter 3.44 o posterior.

```
flutter pub get
flutter analyze
flutter test --exclude-tags network
flutter test test/search_films_network_test.dart
```

- **En GitHub, sin Xcode:** Actions → *Mac and iPhone* → Run workflow. Los
  archivos quedan en *Artifacts*.
- **Publicar para Android, iPhone, Mac y Windows:** Actions → *Publish*. Reúne lo que han
  compilado *Mac and iPhone* y *Build and Release* (sin etiqueta) y los APK ya
  firmados, que se suben a la rama `apk-firmados`; la borra al terminar.
- **El `.dmg`** se hace con `scripts/package_macos.sh` después de `flutter build
  macos --release`: mete el motor de torrents y vuelve a firmar la app.
- **En el Mac:** hacen falta Xcode y CocoaPods, y descargar el motor de
  torrents; los archivos y sus huellas están en
  `.github/actions/torrserver-binaries/action.yml`. La ruta del proyecto no
  debe tener espacios.
- El `.ipa` sale sin firmar: lo firma `instalar/Instalar en iPhone.command`. Las
  versiones se publican con etiquetas sin «v» (`2.0.0`): las que la llevan ponen en
  marcha la compilación para todas las plataformas. El `.dmg` no está
  notarizado: macOS avisa al abrirlo.

## Dónde está cada cosa

| Qué | Archivo |
|---|---|
| Fuentes de reproducción | `lib/services/stream/stream_service.dart` |
| Fuentes de anime | `lib/services/anime/anime_stream_service.dart` |
| Addons y búsqueda | `lib/services/addon/addon_manager.dart` |
| Títulos traducidos | `lib/services/titles/title_translations.dart` |
| Audio de las fuentes | `lib/widgets/player/source_audio.dart` |
| Gestos del reproductor | `lib/services/player/player_brightness.dart`, `swipe_level.dart` |
| Búsqueda inteligente | `lib/utils/search/smart_search.dart` |
| Estrenos por fecha | `lib/services/releases/release_service.dart` |
| Avisos | `lib/services/releases/release_alerts.dart` |
| Pantalla de la campanita | `lib/pages/news/news_page.dart` |
| Orden de los resultados | `lib/utils/search/relevance_scorer.dart` |
| Portada | `lib/pages/catalog/type_catalog_page.dart` |
| Gustos y recomendaciones | `lib/services/taste/taste_service.dart` |
| Pantalla de gustos | `lib/pages/taste/taste_picker_page.dart` |
| Catálogos por servicio | `lib/services/streaming/streaming_catalogs.dart` |
| TV en vivo | `lib/services/iptv/iptv_controller.dart` |
| Enviar a otra pantalla | `lib/services/cast/`, `lib/widgets/player/player_cast_sheet.dart` |
| Ajustes a la vista y avanzados | `lib/pages/settings/settings_page.dart`, `advanced_settings_page.dart` |
| Normas de código | `AGENTS.md`, `docs/CONVENTIONS.md` |
