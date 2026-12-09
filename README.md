# OSCQontrol (iPhone, iPad, Mac, Windows, Linux)

<!-- release-downloads:start -->
**LATEST VERSION · [v1.0.0](https://github.com/PixelStereo/OSCQontrol/releases/tag/v1.0.0)**

[![macOS Apple Silicon](https://img.shields.io/badge/macOS-Apple_Silicon-6b7787?style=for-the-badge&logo=apple&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-macos-universal-v1.0.0.zip)&nbsp;&nbsp;[![macOS Intel](https://img.shields.io/badge/macOS-Intel-515b69?style=for-the-badge&logo=apple&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-macos-universal-v1.0.0.zip)&nbsp;&nbsp;[![Windows Installer](https://img.shields.io/badge/Windows-Installer-2b6fb6?style=for-the-badge&logo=windows&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-windows-x64-v1.0.0-Setup.exe)&nbsp;&nbsp;[![Linux AppImage](https://img.shields.io/badge/Linux-AppImage-b8821c?style=for-the-badge&logo=linux&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-linux-x64-v1.0.0.AppImage)&nbsp;&nbsp;[![Raspberry Pi AppImage](https://img.shields.io/badge/Raspberry_Pi-AppImage-a22846?style=for-the-badge&logo=raspberrypi&logoColor=white&labelColor=1a1c20)](https://github.com/PixelStereo/OSCQontrol/releases/download/v1.0.0/OSCQontrol-linux-arm64-v1.0.0.AppImage)
<!-- release-downloads:end -->

OSCQontrol mobile explore les appareils **OSCQuery** de ton réseau et les joue sur des pages de contrôles tactiles : les mêmes fonctions que le logiciel bureau de Pixel Stereo, pensées pour les doigts. Les interfaces s'échangent dans les deux sens (fichiers `.oscqontrol`).

Flutter, iOS en premier (Android suivra : le code est le même, seuls les projets natifs restent à régler). Le même code tourne sur **Mac, Windows et Linux** (`macos/`, `windows/`, `linux/`) ; sur ordinateur, l'app sert aussi **la page de contrôles à n'importe quel navigateur du réseau**.

## Page web (ordinateur)

OSCQontrol sert son interface web sur `http://<adresse de l'ordinateur>:47800/` (Préférences › « Web page on the network », avec un code facultatif de 4 à 32 lettres ou chiffres) :

- `/` : l'interface complète. Les appareils et leur arbre à gauche (en ajouter, y déclarer des adresses OSC), la page à droite : glisser une adresse ou un nœud sur la page, pages, annuler et rétablir, ouvrir et enregistrer un fichier, préférences des nouveaux contrôles. Elle répond sur l'ordinateur lui-même ; depuis une autre machine, seulement si un code est défini.
- `/control` : les contrôles seuls (la page des applications de bureau Pixel Stereo) : un téléphone, une tablette ou un autre ordinateur les joue et édite la page (déplacer, supprimer, copier, coller, réglages d'une tuile, filtres, physique).

Les valeurs passent par le même moteur que le doigt : la limite gratuite (5 widgets), les filtres et la physique s'y appliquent.

- `lib/net/web_server.dart` : le serveur (HTTP, WebSocket, code, origine, CSP) et le protocole, décrit en tête du fichier.
- `lib/net/web_shell.dart`, `assets/web/shell.html` : l'interface complète servie à `/` (écrite ici, à modifier à la main) ; `lib/net/web_edit.dart` : ce qu'une page peut changer d'une tuile.
- `assets/web/controls.html` : la page, générée par `python3 tool/extract_web_page.py` à partir de pxs-qt (`src/controls/pxs/ControlsPage.h`). Ne pas la modifier à la main.
- Pas encore portés : le catalogue de filtres de l'inspecteur, `edit` (réglages d'une tuile) et `physicsWidget`.

## Version gratuite et numéros de série

Gratuite, une page tient **5 widgets** (`Store.freeWidgets`) ; un achat unique lève la limite. iOS et Android passent par le store (`in_app_purchase`). Mac, Windows et Linux n'utilisent aucun store : un **numéro de série** signé (Ed25519), vérifié dans l'application sans serveur (paywall ou À propos).

La clé privée reste chez toi, hors de tout dépôt, avec une copie : perdue, plus aucun numéro pour les applications déjà diffusées ; divulguée, n'importe qui peut en fabriquer.

```sh
dart run tool/licence.dart keygen ~/oscqontrol.licencekey            # une fois : écrit la clé publique dans lib/state/licence_key.dart, à committer
dart run tool/licence.dart issue ~/oscqontrol.licencekey "Nom du client"
```

Le numéro porte le nom du client et la date ; il n'est pas lié à une machine. Le code étant public, ceci n'empêche pas quelqu'un de retirer la vérification et de recompiler.

## Ce que fait l'app

- **Appareils** : découverte Bonjour (`_oscjson._tcp`), ajout à la main (`adresse:port`), appareils **OSC simples** (adresse + port UDP, les adresses sont déclarées à la main, avec leur type et leur plage). Arbre des paramètres avec filtre, retour des valeurs en direct (WebSocket `LISTEN`, sinon interrogation).
- **Pages de contrôles** sur une grille de 12 colonnes : faders (grand, fin, vertical), encodeur, nombre, interrupteur, boutons, menu, bouton maintenu / tap, couleur, pad XY, ADSR, multi-sliders, pad à plusieurs boules, et les vues (vumètre à crête, lecture, graphe, LED). Plusieurs doigts à la fois, retour haptique, double tap pour revenir à la valeur par défaut.
- **Texte, messages à plusieurs valeurs, signaux** : un paramètre `s` est un champ de texte ; un message à plusieurs valeurs (`iis`, `ff`…) est un champ de ses valeurs, et chacune (`/clock/sync#2`) est un paramètre à part ; un signal sans valeur est un voyant qui clignote à chaque message.
- **Édition au doigt** : appui long pour déplacer, coin pour redimensionner, les autres tuiles font de la place ; sélection multiple, dupliquer, copier / coller, annuler / rétablir, sections, pages, **vues** (mises en page nommées).
- **Ajouter un paramètre** : un tap ouvre le choix du widget, le bouton + l'ajoute avec le widget par défaut, un nœud entier devient une section ou une page, glisser-déposer depuis l'explorateur sur iPad (déposer sur une tuile change son adresse).
- **Un contrôle, plusieurs paramètres** (multi-cibles) : plage, courbe et axe par cible, retour d'une cible ; XY pad sur deux nombres.
- **Filtres** (18 : lissage, forme, temporisation, déclencheurs, courbe dessinée) et **physique** (Interpolate, Mass-Spring) par tuile.
- **OSCQontrol est lui-même un appareil OSCQuery** : `/oscqontrol/page`, `/oscqontrol/pages/…`, `/oscqontrol/view`, `/oscqontrol/views/…`, `/oscqontrol/controls/<page>/<clé>` (UDP 47801, HTTP 47802), annoncé sur le réseau.
- Ouvre et enregistre ses interfaces en fichiers `.oscqontrol` (Fichiers, AirDrop, partage).

## Organisation du code

| Dossier | Rôle |
|---|---|
| `lib/core` | Dart pur : modèle de contrôle et JSON `.oscqontrol`, codec OSC, arbre OSCQuery, filtres, physique, grille |
| `lib/net` | Client OSCQuery (HTTP, WebSocket, UDP), serveur OSCQuery, découverte Bonjour |
| `lib/state` | Appareils, page, moteur de jeu, appareil OSCQontrol, sauvegarde automatique |
| `lib/ui` | Thème, tuiles et widgets (`controls/`), grille, explorateur, inspecteur, feuilles |
| `test` | Tests du cœur, du réseau (contre un faux appareil), des gestes |
| `tool` | `fake_device.dart` (un appareil OSCQuery pour essayer), générateur d'icône |

```sh
tool/fetch_pxs.sh   # une fois, et après un changement de version de pxs-flutter (pour compiler l'app ; ./build.sh le fait)
flutter pub get
PXS_C_LIBRARY=/chemin/de/libpxs_c.dylib flutter test   # cmake -S pxs-core -B /tmp/pxs -DPXS_CORE_BUILD_SHARED_C=ON && cmake --build /tmp/pxs --target pxs_c
dart run tool/fake_device.dart    # puis ajoute 127.0.0.1:5678 dans OSCQontrol
flutter run
```

## Build et TestFlight

Le workflow `iOS TestFlight` (`.github/workflows/ios-testflight.yml`) analyse, teste, signe, construit l'IPA et l'envoie sur TestFlight à chaque push sur `codex/mobile-foundation`. Secrets GitHub Actions : `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_IDENTIFIER`, `APP_STORE_CONNECT_PRIVATE_KEY` (contenu du `.p8`) et `CERTIFICATE_PRIVATE_KEY` (clé RSA PEM du certificat Apple Distribution). Identifiant de l'app : `com.pixelstereo.oscqontrol`.

Le workflow `Flutter builds` analyse, teste et compile l'APK Android de debug.

Le workflow `Android release` construit l'App Bundle signé ; un tag `vX.Y.Z` l'envoie aussi sur la piste interne de Google Play. Secrets : `PXS_READ_TOKEN`, `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` et `PLAY_SERVICE_ACCOUNT_JSON` (compte de service autorisé dans la Play Console). Le premier bundle se dépose à la main dans la console : l'API refuse une app sans version. Identifiant : `com.pixelstereo.oscqontrol`.

## Télécharger et installer (ordinateur)

- **macOS** (Apple Silicon et Intel) : décompresser, glisser `OSCQontrol.app` dans Applications. L'app est signée « ad hoc », sans certificat Apple ni notarisation : au premier lancement, l'autoriser dans Réglages Système › Confidentialité et sécurité › « Ouvrir quand même ». Si macOS la dit endommagée, et seulement pour un fichier téléchargé ici : `xattr -dr com.apple.quarantine /Applications/OSCQontrol.app`.
- **Windows** : lancer l'installateur (non signé : « Informations complémentaires » › « Exécuter quand même »).
- **Linux et Raspberry Pi 4/5 (64 bits)** : `chmod +x OSCQontrol-linux-*.AppImage` puis la lancer, ou décompresser l'archive `.tar.gz` et lancer `oscqontrol`. GTK 3 doit être installé.

## Publier une version

Mettre le numéro dans `pubspec.yaml` (`version:`) et dans `kVersion` (`lib/ui/sheets.dart`), fusionner, puis pousser le tag `vX.Y.Z` correspondant : le workflow `Desktop builds` construit, démarre et publie les fichiers, et met à jour les liens ci-dessus. Un tag qui ne correspond pas à `pubspec.yaml` échoue.

## Licence

© 2026 Pixel Stereo, tous droits réservés. Le code est publié pour être lu : il n'est pas open source, et seul Pixel Stereo peut distribuer ou vendre OSCQontrol. Voir [LICENSE](LICENSE). Les versions publiées auparavant sous AGPL-3.0 restent sous AGPL-3.0.
