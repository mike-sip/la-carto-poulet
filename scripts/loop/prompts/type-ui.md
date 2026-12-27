**UI/UX.** Regarde les écrans, pas seulement le code. Cherche dans cet ordre, et ne passe à la suite que si le niveau au-dessus ne donne rien :

1. **Défauts :** texte coupé ou qui se chevauche, contraste insuffisant, cible de moins de 44 pt, état vide, de chargement ou d'erreur manquant, libellé VoiceOver absent, espacement hors de l'échelle. Référence : la « UI check » de `SPEC.md`.
2. **Friction :** étape inutile, action principale peu visible, message qui n'aide pas, retour absent après un geste.
3. **Goût du jour :** composants et recommandations actuels d'Apple. Vérifie-les sur developer.apple.com avec WebFetch, ne te fie pas à ta mémoire. Une API plus récente qu'iOS 17 garde un repli `if #available`. Vise ce qui rend l'app plus claire ou plus agréable, jamais l'effet pour l'effet.

Ne modernise pas un écran déjà modernisé par une PR fusionnée il y a moins de 30 jours. Un défaut, lui, se corrige toujours.
