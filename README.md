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

La CI GitHub analyse le code et construit des artefacts iOS simulateur et Android debug. Codemagic peut générer une IPA signée et la déposer sur TestFlight après configuration de l’intégration App Store Connect et de la signature Apple.
