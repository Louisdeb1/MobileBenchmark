# Apps iPad

Des applications et des jeux natifs pour iPad Pro M1 (iPadOS 26), compilés en **IPA non signées** par GitHub Actions. Il n'y a pas besoin de Mac.

| App | Dossier | Ce qu'elle fait |
| --- | --- | --- |
| **Particules** | `Particules/` | Bac à sable GPU (Metal) : jusqu'à 2 millions de particules à 120 Hz. Plusieurs doigts pour attirer, repousser ou faire tourbillonner, Apple Pencil sensible à la pression, gravité suivant l'inclinaison de l'iPad. |
| **Shader Lab** | `ShaderLab/` | Éditeur de shaders Metal en direct : coloration syntaxique, compilation à la volée, erreurs cliquables, aperçu interactif au doigt, 10 exemples. |
| **Révise** | `Revise/` | Flashcards générées par l'IA de l'iPad à partir d'un PDF, de photos, d'un scan ou d'un texte, puis révision espacée (SM-2) et statistiques. |
| **Cap** | `Cap/` | Tableau de bord de vie : budget, habitudes, objectifs, journal d'humeur, bilan IA de la semaine et questions sur vos données, verrouillage Face ID, sauvegarde et exports. |

### Jeux

Les jeux partagent un moteur Metal (`Shared/`). Archipel et Refuge y ajoutent un monde commun : terrain procédural de plus de 10 km de côté, eau, ciel physique avec cycle jour-nuit, ombres, herbe, végétation instanciée et météo. Astral et Prisme n'utilisent que la base du moteur (post-traitement, maillages, commandes) et dessinent avec leurs propres shaders. Tracé est en SwiftUI pur, sans Metal.

| Jeu | Dossier | Le principe |
| --- | --- | --- |
| **Archipel** | `Archipel/` | Exploration d'un archipel : sept phares éteints à rallumer, planeur, barques, villages habités, 34 espèces à consigner dans le bestiaire. |
| **Refuge** | `Refuge/` | Survie sur une côte froide après un naufrage : faim, chaleur et santé, récolte, artisanat, construction d'un abri, loups et ours. Trois tours de signal à allumer sur les sommets pour appeler un navire. |
| **Astral** | `Astral/` | Odyssée spatiale dans six systèmes reliés par des portes de saut : planètes générées sur le GPU, stations et marché, contrats, pirates, minage, croisière et pilote automatique. Cinq épaves anciennes à scanner pour ouvrir la porte du Cœur, où tourne un trou noir. Sauts dans un tunnel d'hyperespace, missiles à tête chercheuse, explosions avec onde de choc et débris, et un boss : Le Léviathan, cuirassé pirate de 215 m dont les quatre tourelles alimentent le bouclier. Quatre vaisseaux au hangar et dix livrées à l'atelier de peinture. Des troupeaux de baleines stellaires au-dessus des géantes gazeuses, treize courses d'anneaux chronométrées avec médailles, des batailles entre patrouilles et pirates et des appels de détresse en chemin, sur une batterie qui entre en jeu dès que ça tire. |
| **Prisme** | `Prisme/` | Tir d'arcade à deux sticks dans une arène néon. La grille du fond est élastique : les explosions la creusent, les puits la tirent. Sept ennemis aux comportements distincts, multiplicateur à ramasser, mode Classique (vies et bombes) et mode Trois minutes. |
| **Tracé** | `Trace/` | Puzzles au stylo sur une feuille de cahier : dessinez des traits pour guider une bille jusqu'à l'anneau rouge. Trente feuilles en trois chapitres (ressorts, pointes, courants d'air, portes, hélices, zones interdites) ; moins d'encre, plus d'étoiles. |

Révise et Cap utilisent **Apple Intelligence**, qui fonctionne entièrement sur l'appareil. Elle doit être activée dans *Réglages › Apple Intelligence et Siri*. Sans elle, les deux apps restent utilisables, sans les fonctions IA.

## 1. Récupérer les IPA

1. Sur GitHub, ouvrez l'onglet **Actions** du dépôt, puis le workflow **Build iPad apps (IPA)**.
2. À chaque push qui modifie `iPadApps/`, seules les apps modifiées sont recompilées, l'une après l'autre sur un même Mac (`macos-15-intel` par défaut, car les Mac ARM gratuits de GitHub sont souvent saturés). Pour changer de machine, créez la variable de dépôt `IPAD_MAC_RUNNER` (par ex. `macos-latest`) dans *Settings › Secrets and variables › Actions › Variables*.
3. Ouvrez la dernière exécution réussie. En bas de la page, téléchargez l'artefact **`iPad-apps-ipa`** : le zip contient les IPA des apps recompilées par cette exécution (par exemple `Archipel.ipa`, `Refuge.ipa`). Le tableau en haut de la page indique le résultat de chaque app.
4. Si une compilation échoue, les autres IPA sont quand même publiées, et l'artefact **`build-logs`** contient les journaux complets.

Les artefacts sont conservés 30 jours.

## 2. Installer sur l'iPad

Les IPA ne sont pas signées. Il faut donc les signer avec votre identifiant Apple au moment de l'installation.

### Avec Sideloadly (Windows ou Mac), le plus simple

1. Installez [Sideloadly](https://sideloadly.io) sur l'ordinateur, ainsi qu'iTunes (version du site d'Apple, pas celle du Microsoft Store) sous Windows.
2. Branchez l'iPad en USB et faites « Faire confiance à cet ordinateur ».
3. Glissez le fichier `.ipa` dans Sideloadly, saisissez votre identifiant Apple, puis cliquez sur **Start**.
4. Sur l'iPad, faites confiance au certificat dans *Réglages › Général › VPN et gestion de l'appareil*.
5. Activez le mode développeur dans *Réglages › Confidentialité et sécurité › Mode développeur*. L'iPad redémarre, puis confirmez.

### Avec AltStore

Installez AltServer sur l'ordinateur, puis AltStore sur l'iPad (voir [altstore.io](https://altstore.io)). Ouvrez ensuite le `.ipa` depuis l'app Fichiers avec AltStore. AltStore peut renouveler les apps automatiquement en Wi-Fi.

### Limites d'un identifiant Apple gratuit

- Les apps expirent au bout de **7 jours**. Il suffit de les réinstaller ou de les rafraîchir : **les données sont conservées**.
- **3 apps** installées de cette façon au maximum en même temps. Pour en avoir davantage, il faut un compte développeur payant (1 an de validité, sans limite), ou alterner.

## 3. Prise en main rapide

- **Particules** : touchez l'écran. Le bouton en haut à gauche ouvre les réglages (outil, palette, nombre de particules, forme de départ, bords). Inclinez l'iPad pour la gravité.
- **Shader Lab** : choisissez un exemple dans la barre latérale et modifiez le code. L'aperçu se recompile tout seul et **⌘R** force la compilation. Touchez une erreur pour aller à la ligne. Votre fonction est `shade(uv, p, u)`, le menu **… › Aide-mémoire** liste les variables et les fonctions disponibles.
- **Révise** : *Générer* › importez un PDF ou des photos › relisez et cochez les cartes › enregistrez dans un paquet. Révisez depuis *Aujourd'hui*, avec les touches 1 à 4 au clavier.
- **Cap** : au premier lancement, choisissez « Découvrir avec des exemples » pour voir l'app remplie, puis *Réglages › Tout effacer* pour démarrer pour de vrai. Le bilan IA se trouve dans *Bilans IA*.
- **Archipel** : joystick à gauche, glisser à droite pour regarder, pincer pour zoomer. Sautez puis appuyez de nouveau sur Saut pour planer. Les phares rallumés servent de voyage rapide depuis la carte.
- **Refuge** : fouillez l'épave, ramassez branches, silex et fibres, puis fabriquez corde, torche et hache depuis le **sac**. Le bouton orange frappe (ou tire, ou pose une pièce en mode construction), la bulle au centre récolte et ouvre. Un feu de camp et un toit vous gardent au chaud la nuit ; un lit fixe le point de réveil.
- **Astral** : joystick à gauche pour diriger, curseur de poussée tout à droite, gros bouton pour tirer. Gardez un ennemi dans le nez une seconde : le carré jaune se resserre et vire au rouge, le bouton *Missile* tire alors un missile qui le poursuit. Les stations rechargent les huit missiles gratuitement. Pour affronter Le Léviathan, prenez le contrat *Prime : Le Léviathan* dans une station de la Lanterne (ou une station militaire) : détruisez d'abord ses tourelles, puis la coque. La **carte** (en haut à droite) choisit une destination ; le bouton *Pilote* s'y rend seul, en passant en croisière quand la voie est libre. Amarrez-vous en station pour vendre le minerai, accepter des contrats et améliorer le vaisseau. Écoutez les rumeurs au comptoir : elles placent les épaves sur la carte. L'onglet *Hangar* de la station vend le Mistral, le Bastion et l'Albatros, et repeint le vaisseau que vous pilotez. Au-dessus d'une géante gazeuse, approchez les baleines et maintenez le bouton *Action* pour enregistrer leur chant. Près des stations, traversez l'arche verte pour lancer le chrono d'une course (le pilote automatique y est interdit). En vol, une bataille ou un appel de détresse peut éclater devant vous : chaque pirate abattu rapporte une prime de guerre.
- **Prisme** : joystick gauche pour bouger, joystick droit pour viser ; tant qu'il est tenu, le vaisseau tire. Le bouton orange lâche une bombe qui vide l'arène. Les éclats verts laissés par les ennemis augmentent le multiplicateur, qui est divisé par deux à chaque vaisseau perdu. Au clavier : ZQSD (WASD en QWERTY) pour bouger, IJKL pour tirer, Espace pour la bombe. Manette : deux sticks, une gâchette pour la bombe. La *visée automatique* des réglages permet de jouer d'une seule main.
- **Tracé** : dessinez au doigt ou au Pencil, puis touchez *Lâcher la bille*. Si elle tombe, vos traits restent : corrigez et relâchez. La jauge d'encre porte deux repères ; terminer sous le premier donne trois étoiles. Les hélices restent immobiles tant que vous dessinez et démarrent avec la bille, et la physique avance par pas fixes, que l'écran tourne à 60 ou à 120 images par seconde : un même tracé donne toujours le même résultat. Une feuille s'ouvre dès que l'une des deux précédentes est réussie.
- **Clavier et manette** (Archipel et Refuge) : ZQSD (WASD en QWERTY) ou flèches pour marcher, Espace pour sauter, Maj pour courir, E pour interagir. Dans Refuge : F frapper, I sac, B construire, R tourner, X démonter, A changer d'outil (Q en QWERTY). Manette : A saut, X interagir, gâchette droite frapper, Y sac, bouton gauche construire.
- **Astral au clavier** : ZQSD ou flèches pour diriger, A et E pour le roulis, R et F pour la poussée, Espace tir, Maj boost, C croisière, T pilote automatique, Entrée amarrage et scan, M carte, X missile. Manette : stick gauche, gâchette droite tir, clic du stick droit missile, gâchette gauche boost, boutons d'épaule pour la poussée, Y croisière, X pilote, A action, B carte.

## 4. Modifier une app

Chaque app est un projet [XcodeGen](https://github.com/yonaskolb/XcodeGen) :

```
iPadApps/
  <App>/
    project.yml        configuration du projet (bundle ID, Info.plist, version)
    Sources/           code Swift (SwiftUI, Metal…)
    Resources/         icône, shaders, etc.
    ci-check.sh        vérifications propres à l'app (facultatif)
  tools/make_icons.py  génère les icônes (python3 + Pillow)
  tools/simulator_shots.sh  captures et vérifications dans le simulateur
```

Modifiez les fichiers, poussez, et le workflow recompile l'app concernée.

Un second workflow, **iPad screenshots (simulator)**, lance Tracé et Prisme dans un simulateur d'iPad et publie des captures de chacun (artefact `ipad-screenshots`). Pour Tracé, il rejoue en plus une solution de référence par feuille avec le code du jeu, à 60 et 120 images par seconde puis avec des images irrégulières, et échoue si l'une d'elles ne décroche pas trois étoiles. Enfin, deux tests d'interface jouent avec des doigts simulés : dans Tracé, un doigt trace une pente sur la première feuille, lâche la bille et exige trois étoiles ; dans Prisme, les pouces lancent une partie de trois minutes sans visée automatique, passent par la pause, tirent dans huit directions et doivent marquer des points.

Sur un Mac :

```sh
brew install xcodegen
cd iPadApps/Cap && xcodegen generate && open Cap.xcodeproj
```
