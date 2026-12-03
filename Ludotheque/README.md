# 🎮 Ludothèque : tes gros jeux sur ton serveur, joués sur ton iPad

Ludothèque garde toute ta collection de jeux (IPA iOS, ISO et ROM d'émulateurs) sur
ton serveur de stockage. Sur l'iPad, elle n'apporte que le jeu auquel tu veux jouer,
puis le retire quand tu as fini. Ton iPad de 128 Go ne se remplit plus.

```
 ┌──────────── Serveur (NAS, PC, Raspberry…) ─────────────┐        ┌────────── iPad ──────────┐
 │  Jeux/                                                  │  Wi-Fi │  App Ludothèque          │
 │   ├─ iOS/        MonJeu.ipa                             │ ─────► │   • parcourir la         │
 │   ├─ PS2/        God of War.iso   God of War.jpg        │        │     collection           │
 │   ├─ PSP/        Patapon.cso                            │ ◄───── │   • copier / supprimer   │
 │   └─ GBA/        Pokemon.gba                            │        │   • installer / ouvrir   │
 │  ludotheque_server.py   (port 8765)                     │        │     dans l'émulateur     │
 └─────────────────────────────────────────────────────────┘        └──────────────────────────┘
```

## ⚠️ Ce qu'iPadOS permet ou non

iPadOS **n'autorise aucune app à s'exécuter directement depuis un disque réseau**.
Le système exige que le code d'un jeu soit installé dans le stockage interne de l'iPad.
Aucune app, signée ou non, ne peut contourner cette règle sans jailbreak. Ludothèque fait
donc ce qui se rapproche le plus d'un stockage réseau pour jeux :

| Type de jeu | Ce que fait Ludothèque |
|---|---|
| **Jeux iOS en IPA** (sideload) | L'IPA reste sur le serveur. Un bouton l'envoie à SideStore, AltStore ou TrollStore, ou bien Ludothèque la copie et tu choisis « Installer avec… ». Quand tu as fini, tu « décharges » le jeu pour récupérer la place sans perdre ta progression. |
| **Jeux d'émulateur** (ISO, CSO, CHD, RVZ, ROM…) | Ludothèque copie le jeu sur l'iPad à la vitesse du Wi-Fi (compte 1 à 2 minutes pour un ISO PS2 de 4 Go en Wi-Fi 6), tu l'ouvres dans l'émulateur, puis tu supprimes la copie d'un geste. |
| **Jeux de l'App Store** (Genshin, CoD…) | Impossible : leurs données vivent dans le bac à sable privé du jeu, qu'aucune autre app ne peut déplacer. |
| **Jeux PC** | Si ton serveur a une carte graphique, utilise plutôt le *streaming* : [Sunshine](https://github.com/LizardByte/Sunshine) sur le serveur + Moonlight (App Store) sur l'iPad. Le jeu tourne sur le serveur et n'occupe aucune place sur l'iPad. |

## 1. Installer le serveur

Il suffit d'un **Python 3.8+**, sans aucune dépendance. Le serveur tourne sur Linux, Windows, macOS ou un NAS.

```bash
python3 ludotheque_server.py --root /chemin/vers/Jeux --token monmotdepasse
```

Au démarrage, il affiche l'adresse à saisir dans l'app :

```
Ludothèque 1.0.0 — 42 jeux dans /srv/Jeux
  Adresse à saisir dans l'app : 192.168.1.20:8765
```

Options : `--port 8765`, `--name "Mon NAS"` (nom affiché dans l'app), `--read-only` (interdit l'envoi
depuis l'iPad), `--quiet`. Chaque option a aussi sa variable d'environnement : `LUDOTHEQUE_ROOT`,
`LUDOTHEQUE_TOKEN`, `LUDOTHEQUE_PORT`, etc.

> Mets toujours un `--token` : sans mot de passe, n'importe quel appareil de ton réseau peut lire tes jeux.
> Le serveur est prévu pour ton réseau local, ne l'expose pas sur Internet.

### Avec Docker (Synology, Unraid, TrueNAS, Portainer…)

Dans `docker-compose.yml`, remplace `/chemin/vers/tes/Jeux` et le mot de passe, puis :

```bash
cd Ludotheque/Server
docker compose up -d
```

### Sous Windows

Installe Python depuis python.org, puis dans un terminal :

```powershell
py ludotheque_server.py --root "D:\Jeux" --token monmotdepasse
```

Autorise Python dans le pare-feu Windows (réseau privé) quand Windows le demande.

### Ranger ses jeux

Le serveur parcourt tout le dossier et ses sous-dossiers. Le **nom du dossier** sert à reconnaître
la console (`PS2`, `PSP`, `GameCube`, `Switch`, `3DS`, `GBA`, `SNES`, `N64`, `iOS`…), ce qui est
utile pour les `.iso`, communs à plusieurs consoles.

- Formats reconnus : `.ipa .tipa .iso .chd .cso .pbp .rvz .gcm .gcz .wbfs .wia .nsp .xci .3ds .cia .nds .gba .gb .gbc .nes .sfc .smc .n64 .z64 .md .gen .cdi .zip .7z`
- **Jaquette** : place une image `.jpg`/`.png` portant le même nom que le jeu (`God of War.iso` + `God of War.jpg`), soit à côté, soit dans un sous-dossier `covers/`.
- Préfère les formats en **un seul fichier** (CHD, ISO, RVZ, CSO). Les jeux en `.cue` + plusieurs `.bin` ne sont pas gérés.
- Les dossiers système (`@eaDir`, `#recycle`, fichiers cachés…) sont ignorés.

Tu peux aussi vérifier le serveur depuis Safari : `http://192.168.1.20:8765/?token=monmotdepasse`.

## 2. Installer l'app sur l'iPad

L'IPA est compilée par GitHub Actions (workflow **Build Ludothèque IPA**) à chaque modification du
dossier `Ludotheque/`.

1. Dans l'onglet **Actions** du dépôt, ouvre le dernier run de « Build Ludothèque IPA » et télécharge l'artefact **Ludotheque-IPA-…** (un par type de Mac, au contenu identique). C'est un zip contenant `Ludotheque.ipa`.
   - Autre option : lance le workflow à la main (*Run workflow*) en cochant « Publier aussi l'IPA dans une release ». Tu obtiens un lien direct vers l'IPA dans la release `ludotheque-latest`.
2. L'IPA n'est pas signée. Installe-la avec ton outil habituel : **FlareStore** (voir ci-dessous), **SideStore**, **AltStore**, **Sideloadly** (depuis un PC ou un Mac) ou **TrollStore**.
3. Au premier lancement, accepte l'accès au **réseau local**. Sans cette autorisation, l'app ne voit pas le serveur. Tu peux la réactiver plus tard dans Réglages › Confidentialité › Réseau local.
4. Dans l'onglet **Serveur**, saisis l'adresse (`192.168.1.20:8765`) et le mot de passe, puis touche « Enregistrer et tester ».

### Avec l'app FlareStore

**Installer Ludothèque elle-même**

1. Récupère `Ludotheque.ipa` sur l'iPad. Tu peux ouvrir l'artefact **Ludotheque-IPA-…** dans Safari, connecté à GitHub : l'app Fichiers décompresse le zip. Tu peux aussi télécharger l'IPA depuis la release `ludotheque-latest`, si tu l'as publiée.
2. Dans FlareStore : **Settings › Certificates › Add Certificate**, ajoute ton `.p12` et ton `.mobileprovision`, si ce n'est pas déjà fait.
3. Sur l'accueil de FlareStore, touche **+ Import** et choisis `Ludotheque.ipa`. Ensuite, onglet **Library** › l'IPA › **Sign** › **Install**, puis accepte la demande d'installation.
4. Si l'installation n'aboutit pas, vérifie qu'aucun bloqueur de pub, VPN ou DNS ne bloque `*.flarestore.vip`.

**Installer tes jeux IPA**

- **Méthode 1, la source Ludothèque (la plus pratique).** Dans Ludothèque, onglet **Serveur**, touche « Copier le lien de la source ». Dans FlareStore, ajoute une source (*Repository*) et colle le lien. Tous les IPA de ton serveur apparaissent alors dans FlareStore, avec nom, version, taille et icône. Tu les installes depuis FlareStore, sans copie dans Ludothèque.
- **Méthode 2, la copie.** Dans Ludothèque, ouvre le jeu et touche **Copier sur l'iPad**. Dans FlareStore, touche **+ Import** › Sur mon iPad › Ludothèque › Jeux › le jeu, puis **Library › Sign › Install**. Une fois le jeu installé, supprime la copie dans Ludothèque.

> Deux points ne sont pas documentés par FlareStore. D'abord, il peut télécharger les IPA d'une source depuis
> l'iPad, ce qui marche avec ton serveur local, ou via ses propres serveurs, qui ne voient pas ton réseau.
> Ensuite, il peut accepter ou refuser les liens `http://`. Si la méthode 1 échoue, la méthode 2 fonctionne
> dans tous les cas. Pour signer, FlareStore peut aussi envoyer l'IPA sur ses serveurs : avec un très gros
> jeu, compte alors sur ta connexion Internet montante.

Le lien de la source contient ton mot de passe (`?token=…`) : ne le partage pas.

## 3. Utilisation

- **Bibliothèque** : tous les jeux du serveur, avec jaquettes, filtres par console, recherche et tri. L'espace libre du serveur et de l'iPad est affiché en haut.
- **Fiche d'un jeu** :
  - *Copier sur l'iPad* : la copie est reprenable et continue en arrière-plan si tu changes d'app. L'app vérifie d'abord qu'il reste assez de place.
  - *Ouvrir dans un émulateur…* ou *Installer avec…* : la feuille de partage d'iPadOS propose PPSSPP, RetroArch, Delta, SideStore, LiveContainer, etc.
  - *Installer directement depuis le serveur* (IPA) : SideStore, AltStore ou TrollStore téléchargent l'IPA eux-mêmes, sans copie dans Ludothèque.
  - *Copier le lien de la source* et *Copier le lien de l'IPA* (IPA) : à coller dans FlareStore ou un autre installateur.
  - *Supprimer de l'iPad* : la copie est effacée et le jeu reste sur le serveur.
- **Sur l'iPad** : tout ce qui a été copié, avec la place occupée. Glisse une ligne pour la supprimer, ou utilise « Tout supprimer ».
- **Transferts** : suivi des copies en cours, et **envoi de fichiers de l'iPad vers le serveur** (pour ranger un IPA, une ROM ou une sauvegarde d'émulateur).
- Les jeux copiés apparaissent aussi dans l'app **Fichiers › Sur mon iPad › Ludothèque › Jeux**. Ils sont exclus de la sauvegarde iCloud.

### Astuces pour économiser la place

- **Émulateurs** : beaucoup copient le jeu dans leur propre stockage à l'import. Une fois le jeu importé, supprime la copie de Ludothèque, sinon il occupe la place deux fois.
- **Jeux IPA** : quand tu fais une pause dans un jeu, va dans Réglages › Général › Stockage iPad › le jeu › **Décharger l'app**. L'app disparaît mais ses données restent. Pour rejouer, réinstalle l'IPA depuis Ludothèque avec le même installateur : tu retrouves en général ta progression.

## Développement

```
Ludotheque/
├── Ludotheque.xcodeproj     projet Xcode (iOS 17+, SwiftUI, aucune dépendance)
├── Ludotheque/              code de l'app
│   ├── TransferManager.swift  téléchargements en arrière-plan + envois
│   ├── LocalStore.swift       jeux copiés sur l'iPad
│   ├── ServerClient.swift     API du serveur
│   └── Views/                 écrans SwiftUI
└── Server/
    ├── ludotheque_server.py   serveur (bibliothèque standard Python)
    ├── test_ludotheque_server.py
    ├── Dockerfile / docker-compose.yml
```

Tests du serveur : `cd Ludotheque/Server && python3 -m unittest -v`

API du serveur (en-tête `Authorization: Bearer <token>` ou paramètre `?token=`) :

| Requête | Rôle |
|---|---|
| `GET /api/info` | nom, version, espace disque, nombre de jeux |
| `GET /api/games` | liste des jeux (chemin, taille, console, jaquette, infos IPA) |
| `GET /api/folders` | dossiers, pour choisir où envoyer un fichier |
| `GET`/`HEAD /files/<chemin>` | téléchargement, avec reprise (`Range`, `If-Range`) |
| `PUT /files/<chemin>[?overwrite=1]` | envoi d'un fichier vers le serveur |
| `GET /source.json` | source au format AltStore (FlareStore, SideStore, Feather, ESign…) listant les IPA |
| `GET /icons/<chemin.ipa>` | icône extraite de l'IPA |
