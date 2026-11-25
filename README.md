# Kadran pour iPhone et iPad

Kadran mobile explore les appareils **OSCQuery** de ton réseau et les joue sur des pages de contrôles tactiles : les mêmes fonctions que [Kadran](https://github.com/PixelStereo/Kadran) sur ordinateur, pensées pour les doigts. Les interfaces s'échangent dans les deux sens (fichiers `.kadran`).

Flutter, iOS en premier (Android suivra : le code est le même, seuls les projets natifs restent à régler).

## Ce que fait l'app

- **Appareils** : découverte Bonjour (`_oscjson._tcp`), ajout à la main (`adresse:port`), appareils **OSC simples** (adresse + port UDP, les adresses sont déclarées à la main, avec leur type et leur plage). Arbre des paramètres avec filtre, retour des valeurs en direct (WebSocket `LISTEN`, sinon interrogation).
- **Pages de contrôles** sur une grille de 12 colonnes : faders (grand, fin, vertical), encodeur, nombre, interrupteur, boutons, menu, bouton maintenu / tap, couleur, pad XY, ADSR, multi-sliders, pad à plusieurs boules, et les vues (vumètre à crête, lecture, graphe, LED). Plusieurs doigts à la fois, retour haptique, double tap pour revenir à la valeur par défaut.
- **Édition au doigt** : appui long pour déplacer, coin pour redimensionner, les autres tuiles font de la place ; sélection multiple, dupliquer, copier / coller, annuler / rétablir, sections, pages, **vues** (mises en page nommées).
- **Ajouter un paramètre** : un tap ouvre le choix du widget, le bouton + l'ajoute avec le widget par défaut, un nœud entier devient une section ou une page, glisser-déposer depuis l'explorateur sur iPad (déposer sur une tuile change son adresse).
- **Un contrôle, plusieurs paramètres** (multi-cibles) : plage, courbe et axe par cible, retour d'une cible ; XY pad sur deux nombres.
- **Filtres** (18 : lissage, forme, temporisation, déclencheurs, courbe dessinée) et **physique** (Interpolate, Mass-Spring) par tuile.
- **Kadran est lui-même un appareil OSCQuery** : `/kadran/page`, `/kadran/pages/…`, `/kadran/view`, `/kadran/views/…`, `/kadran/controls/<page>/<clé>` (UDP 47801, HTTP 47802), annoncé sur le réseau.
- Ouvre et enregistre les fichiers `.kadran` de Kadran ordinateur (Fichiers, AirDrop, partage).

## Organisation du code

| Dossier | Rôle |
|---|---|
| `lib/core` | Dart pur : modèle de contrôle et JSON `.kadran`, codec OSC, arbre OSCQuery, filtres, physique, grille |
| `lib/net` | Client OSCQuery (HTTP, WebSocket, UDP), serveur OSCQuery, découverte Bonjour |
| `lib/state` | Appareils, page, moteur de jeu, appareil Kadran, sauvegarde automatique |
| `lib/ui` | Thème, tuiles et widgets (`controls/`), grille, explorateur, inspecteur, feuilles |
| `test` | Tests du cœur, du réseau (contre un faux appareil), des gestes |
| `tool` | `fake_device.dart` (un appareil OSCQuery pour essayer), générateur d'icône |

```sh
flutter pub get
flutter test
dart run tool/fake_device.dart    # puis ajoute 127.0.0.1:5678 dans Kadran
flutter run
```

## Build et TestFlight

Le workflow `iOS TestFlight` (`.github/workflows/ios-testflight.yml`) analyse, teste, signe, construit l'IPA et l'envoie sur TestFlight à chaque push sur `codex/mobile-foundation`. Secrets GitHub Actions : `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_IDENTIFIER`, `APP_STORE_CONNECT_PRIVATE_KEY` (contenu du `.p8`) et `CERTIFICATE_PRIVATE_KEY` (clé RSA PEM du certificat Apple Distribution). Identifiant de l'app : `com.pixelstereo.oscqontrol`.

Le workflow `Flutter builds` analyse, teste et compile l'APK Android de debug.

## Licence

GNU Affero General Public License v3.0.
