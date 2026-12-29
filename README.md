# PNetflix

App para ver películas, series, anime y TV en vivo en Mac, iPhone, Android,
Windows y Linux. **No trae ninguna fuente de streaming:** las fuentes son los addons
compatibles con Stremio que instales y, en TV, tus listas M3U o tu cuenta
Xtream (incluye de inicio listas públicas de iptv-org).

## Compilar para Mac y iPhone

En GitHub: **Actions → Mac and iPhone → Run workflow**. Al terminar, el `.dmg` y
el `.ipa` quedan en *Artifacts*. No hace falta Xcode.

- **Mac:** la app no está notarizada; macOS avisará la primera vez que la abras.
- **iPhone (iOS 15+):** instala el `.ipa` con AltStore o Sideloadly y tu Apple ID.

## Desarrollo

Flutter 3.44 o posterior: `flutter pub get`, `flutter test --exclude-tags network`.

## Créditos y licencia

Fork de [PlayTorrioMov](https://github.com/MediaHub-Org/PlayTorrioMov), que
desciende de PlayTorrioV3, de Ayman. Licencia [GPL-3.0](LICENSE); los cambios
están en [CHANGELOG.md](CHANGELOG.md). No está afiliado a Netflix.
