# Calibre MN : installer l'app sans Xcode

Votre Mac ne peut pas faire tourner un Xcode assez récent pour iOS 27. La solution :

1. **GitHub** compile l'app gratuitement sur un Mac récent, dans le cloud, et vous donne un fichier `CalibreMN.ipa`.
2. **Sideloadly**, installé sur votre Mac, signe ce fichier avec votre identifiant Apple et l'installe sur l'iPhone par câble.

## 1. Compiler l'app sur GitHub (une seule fois)

1. Créez un compte gratuit sur github.com.
2. Cliquez sur **+ › New repository**. Nom : `calibre-mn`. Choisissez **Public** (compilation gratuite et illimitée ; le code est visible, mais il ne contient rien de personnel). Cliquez sur **Create repository**.
3. Cliquez sur **uploading an existing file**, glissez `project.yml` et le dossier `Sources`, puis **Commit changes**.
4. Ajoutez le fichier de compilation. Le Finder masque les dossiers qui commencent par un point, donc on le crée à la main :
   - **Add file › Create new file** ;
   - dans le nom, tapez exactement `.github/workflows/build.yml` ;
   - collez le contenu du fichier `build.yml.txt` ;
   - **Commit changes**.
5. Ouvrez l'onglet **Actions**. La compilation démarre seule et dure environ 5 minutes. Une coche verte indique qu'elle a réussi.
6. Cliquez sur cette compilation, puis en bas sur **CalibreMN-ipa** pour télécharger le zip. Décompressez-le : vous obtenez `CalibreMN.ipa`.

Si la compilation échoue (croix rouge), ouvrez-la, copiez le message d'erreur et envoyez-le à Claude.

## 2. Installer l'app sur l'iPhone avec Sideloadly

1. Téléchargez Sideloadly sur sideloadly.io et installez-le sur le Mac.
2. Branchez l'iPhone en USB et déverrouillez-le. Touchez « Se fier à cet ordinateur » si la question apparaît.
3. Dans Sideloadly, choisissez l'iPhone, tapez votre identifiant Apple, glissez `CalibreMN.ipa` dans la fenêtre, puis cliquez sur **Start**.
4. Sur l'iPhone :
   - activez **Réglages › Confidentialité et sécurité › Mode développeur** (l'iPhone redémarre) ;
   - dans **Réglages › Général › VPN et gestion de l'appareil**, faites confiance à votre identifiant Apple.
5. Ouvrez Calibre MN et autorisez la caméra.

Avec un identifiant Apple gratuit, l'app expire au bout de 7 jours. Il suffit de rebrancher l'iPhone et de relancer Sideloadly avec le même fichier `.ipa` : pas besoin de recompiler.

## 3. Utilisation

1. Sur le Mac, ouvrez la page « Calibrage écran », onglet **Patchs de mesure**, patch **Blanc 255** en plein écran.
2. Tenez l'iPhone à 10–15 cm, parallèle à l'écran, le cadre rouge entièrement dans le blanc.
3. Touchez **Verrouiller l'exposition**, puis réglez la température de l'écran jusqu'à environ 6500 K et une teinte neutre.
4. Quand la luminosité vous convient, touchez **Mémoriser…**. Aux séances suivantes, revenez à 100 %.
5. Onglet **Uniformité** : mesurez le centre puis les 8 autres zones.

Les mesures restent indicatives : la caméra de l'iPhone n'est pas étalonnée comme une sonde.
