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
- **TV en vivo:** sale de las listas M3U y las cuentas Xtream del usuario. De
  fábrica solo vienen listas públicas de iptv-org.

## Decisiones tomadas (no deshacer)

1. **Sin fuentes incluidas.** Se quitaron los extractores de webs. No se
   vuelven a añadir ni se convierten en addons.
2. **Sin cuentas IPTV ajenas.** Se quitó la función que recogía accesos
   publicados en Reddit y en una base externa.
3. **Actualizador desactivado**, porque instalaría encima la app original. Se
   activa compilando con `--dart-define=UPDATE_REPO=dueño/repositorio`.
4. **Idioma principal: español.** Todo texto visible va en los cuatro archivos
   de `lib/l10n/` (en, es, pt, ar).
5. **Buscador:** el primer resultado del addon se respeta siempre, porque
   reconoce títulos en cualquier idioma («El padrino» → *The Godfather*).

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
- [x] Mural «Para ti» y banner en Películas y Series, según lo elegido, lo que
      se ve y los favoritos. Los gustos se guardan solo en el dispositivo.
- [x] Sección Streaming: Netflix, Prime Video, Disney+, HBO Max, Apple TV+ y
      Paramount+. Los datos salen del addon público «Streaming Catalogs», unos
      100 títulos de cine y 100 de series por servicio. Nombres en texto, no logos.
- [x] La portada abre arriba del todo (antes se saltaba el banner).
- [x] Revisión con Gemini: 27 avisos, comprobados uno a uno; corregidos los
      reales (arranque sin red, cuentas Xtream que se borraban sin conexión,
      peticiones que seguían tras salir de la pantalla).
- [x] Probada en el simulador de iPhone (iOS 27.3).

## Por hacer

Prioridad: **películas y series**. La TV en vivo queda como está por ahora.

### 1. Probar en dispositivos reales
- `.dmg`: generado; la firma es válida, abre y el motor de torrents responde.
  Falta revisar sus pantallas a mano.
- `.ipa`: generado, sin instalar todavía en un iPhone de verdad.
- Falta probar la reproducción con un addon de fuentes instalado.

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
  archivos quedan en *Artifacts*. Aún no se ha ejecutado ninguna vez.
- **El `.dmg`** se hace con `scripts/package_macos.sh` después de `flutter build
  macos --release`: mete el motor de torrents y vuelve a firmar la app.
- **En el Mac:** hacen falta Xcode y CocoaPods, y descargar el motor de
  torrents; los archivos y sus huellas están en
  `.github/actions/torrserver-binaries/action.yml`. La ruta del proyecto no
  debe tener espacios.
- El `.ipa` sale sin firmar: se instala con AltStore o Sideloadly. El `.dmg` no está
  notarizado: macOS avisa al abrirlo.

## Dónde está cada cosa

| Qué | Archivo |
|---|---|
| Fuentes de reproducción | `lib/services/stream/stream_service.dart` |
| Fuentes de anime | `lib/services/anime/anime_stream_service.dart` |
| Addons y búsqueda | `lib/services/addon/addon_manager.dart` |
| Orden de los resultados | `lib/utils/search/relevance_scorer.dart` |
| Portada | `lib/pages/catalog/type_catalog_page.dart` |
| Gustos y recomendaciones | `lib/services/taste/taste_service.dart` |
| Pantalla de gustos | `lib/pages/taste/taste_picker_page.dart` |
| Mural | `lib/widgets/home/taste_mural.dart` |
| Catálogos por servicio | `lib/services/streaming/streaming_catalogs.dart` |
| TV en vivo | `lib/services/iptv/iptv_controller.dart` |
| Normas de código | `AGENTS.md`, `docs/CONVENTIONS.md` |
