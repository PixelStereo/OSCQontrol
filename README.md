# Kadran Motion

Une petite app Flutter iOS / Android qui lit l’orientation du téléphone et envoie trois valeurs OSC par UDP à l’adresse et au port saisis :

- `/roll` en degrés ;
- `/pitch` en degrés ;
- `/yaw` en degrés.

Les valeurs viennent de la fusion native des capteurs (Core Motion sur iOS, rotation vector sur Android). Le gyroscope brut mesure une vitesse de rotation ; l’intégrer directement pour obtenir des angles ferait dériver les valeurs. Le yaw est référencé au nord magnétique.

## Lancer l’app

Après installation de Flutter :

```sh
flutter create --project-name kadran --org com.pixelstereo --platforms ios,android .
flutter pub get
bash scripts/prepare_ios.sh # macOS/iOS only
flutter run
```

Sur iPhone, autorise l’accès au réseau local quand iOS le demande. Le téléphone et le récepteur OSC doivent pouvoir communiquer sur le réseau ; le récepteur doit écouter en OSC sur UDP au port indiqué.

La CI GitHub analyse le code et construit des artefacts iOS simulateur et Android debug. Le workflow `iOS TestFlight` (`.github/workflows/ios-testflight.yml`) génère une IPA signée et la dépose sur TestFlight à chaque push sur `codex/mobile-foundation` (ou à la main via *Run workflow*). Il a besoin de quatre secrets GitHub Actions : `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_IDENTIFIER`, `APP_STORE_CONNECT_PRIVATE_KEY` (contenu du `.p8`) et `CERTIFICATE_PRIVATE_KEY` (clé RSA PEM du certificat Apple Distribution).
