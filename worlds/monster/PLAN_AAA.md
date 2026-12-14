# Plan: City of Life soll aussehen wie die 10 KI-Bilder

Stand 14.12.2026. Schritte 0 bis 3 umgesetzt, ab Schritt 4 offen.

## Vor jeder Sitzung
1. Zielbilder ansehen. Sie liegen nur in `E:\Downloads\Downloads.zip` (`01..10_*.jpg`, Vergleich alt/neu
   vom 12.12.: `vergleich.jpg`) und kommen nicht ins Repo.
2. Regeln aus `CLAUDE.md`: nur in `worlds/monster/` arbeiten. Prüfen, ob eine andere Sitzung gerade an
   der Welt arbeitet. Nichts pushen ohne Ja vom Nutzer.
3. Bilder immer aus denselben Kameras machen, mit dem Vergleichswerkzeug (unten), und neben das Zielbild legen.

## Vergleichswerkzeug (Schritt 0)
`worlds/monster/vergleich_tests.gd`, die Kameras stehen in `VIEWS`:

```
Godot_v4.7.2-stable_win64.exe --path . --windowed --position 30000,30000 -- --world=monster --vergleich=<ordner>
```

- Liest die Zielbilder direkt aus der ZIP (`--ziel=<zip>`, Standard `E:/Downloads/Downloads.zip`).
- Schreibt `<ordner>/spiel/*.png` (Spielbild), `<ordner>/paar/*.jpg` (Spiel links, Ziel rechts)
  und `<ordner>/vergleich.jpg` (alle zehn untereinander).
- Gibt je Ansicht FPS und GPU-Zeit bei 1920x1080 aus. `--nur=01,09` nimmt nur diese Ansichten,
  `--kamera=x,y,z,lx,ly,lz,fov` fügt eine eigene Ansicht hinzu (zum Suchen einer Kamera).
- Die Kameras von 03, 05 und 07 treffen das Zielbild nur grob (die KI-Bilder zeigen dort Dinge
  anders, als sie im Spiel stehen).

Ausgangswert (RTX 5070 Ti, 1080p, vor Schritt 1): langsamste Ansicht 09_ivy mit 94 FPS / 10,2 ms GPU,
10_start 101 FPS, 07_stump 108 FPS.
Nach Schritt 3: langsamste Ansicht 09_ivy mit 116 FPS / 8,3 ms GPU (die Scan-Materialien sind billiger als
der alte Detail-Shader), alle anderen über 120 FPS.

## Ehrliche Erwartung
Licht, Farben, Materialien, Bewuchs und Nebel kommen sehr nah heran. Pixelgleich wird es nicht: die
KI-Bilder sind Standbilder, widersprechen sich in Details (z. B. Wolken statt Boden, erfundene Riesenhand
in 02) und zeigen feinere Formen, als flüssig spielbar sind. Bei Widersprüchen gilt: unser Spiel-Layout
bleibt, begehbare Wege bleiben, die Bilder geben den Stil vor. Bodennahe Bilder (09, 10) sind am
wichtigsten, weil man dort spielt.

## Was heute fehlt (bei allen Bildern)
- ~~Bild ist grau und flau.~~ Schritt 1: tiefe Sonne, warm, dunklere Schatten, mehr Kontrast.
- Flächen wirken wie Klötze mit gekachelter Textur. Ziel: einzelne Steine, Bretter, Ziegel mit Kanten.
  Schritt 3: Scan-Texturen ohne Fugen, so liest sich jeder Block als ein Stein; die Formen selbst (Fasen, Kanten) erst in Schritt 5.
- Kaum Bewuchs. Ziel: Gras, Moos, Efeu überall.
- Wolkenmeer und Felsen sind glatt. Ziel: weiche, plastische Wolken und zerklüftete Klippen.
  ~~Wolkenmeer flach~~ Schritt 2. Offen: Nebelfetzen zwischen den Klippen (03, 05, 07) fehlen noch.

## Schritte (Reihenfolge = erst das, was mit wenig Arbeit am meisten bringt)
Aufwand ist grob geschätzt in Arbeitssitzungen.

| # | Schritt | Wo | Bilder | Aufwand | Stand |
|---|---|---|---|---|---|
| 0 | Vergleichswerkzeug und Leistungs-Ausgangswert | `vergleich_tests.gd` | alle | klein | fertig |
| 1 | Licht und Farbe: Sonne, Umgebungslicht dunkler, weniger Dunst oben, Bodennebel, Farbkorrektur, Himmel mit Abendwolken | `look.gd`, `post/grade.gdshader`, `sky/morning.gdshader` | alle | 1 | fertig |
| 2 | Wolkenmeer plastisch, Klippen zerklüfteter mit Moos oben | `mountain/` | 03-08 | 1-2 | fertig: `clouds.gdshader` (Wolkenberge per Parallax mit Eigenschatten), Klippen grau, senkrecht gestreckt, Moos an Kanten und Simsen, Wände seitlich zerklüfteter |
| 3 | Materialien: 2k-PBR (Poly Haven, CC0) für Stein, Holz, Dachziegel, Rost; Moos per Shader auf Oberseiten und in Ritzen | `giant/city.gdshader`, `CITY_MATS` in `giant/gefesselter_gott.gd`, Texturen in `giant/tex/stadt/` | alle | 2 | fertig (siehe unten) |
| 4 | Bewuchs: Gras auf Boden und Felsen, hängender Efeu, Büsche, Moospolster (MultiMesh mit Sichtweite) | `plants/` | 01, 04-10 | 2 | |
| 5 | Stadt-Formen in Blender: unregelmäßige Steine mit Fasen, Dachschindeln, Balken, Fensterrahmen, Geländer, Bretterstege. Wege, Kanäle, Treppenhöhen unverändert | `city2.py` (liegt bei Tobias unter `E:\MonsterFabrik\Gefesselter_Gott\skripte\`, hier nicht vorhanden) -> `giant/model/stadt.glb` | 01-05, 09, 10 | 3-4 | |
| 6 | Riese: Haut mit mehr Relief, nasse Innereien und Stumpf, Ketten rostig mit Glanz | `giant/detail.gdshader`, Texturen | 05-08, 10 | 2 | |
| 7 | Feinschliff: richtige Fackelflammen mit Licht, Blut glänzender, Leistung, Abschlussvergleich | alles | alle | 1-2 | |

## Schritt 3 im Einzelnen (wie es gebaut ist)
- Die Materialien der Stadt (`stadt.glb`) werden beim Laden ersetzt, nicht beim Import: `chunk_import.gd`
  bleibt unverändert, also ist kein Neu-Import der .glb nötig.
- `CITY_MATS` in `gefesselter_gott.gd`: Material -> [Textur, Kachelgröße, entlang UV?, Tönung, Moos, Metall].
  Stein (`stein1-3`: `rock_surface`, `old_sandstone_02`), Putz (`damaged_plaster`) und Eisen (`rust_coarse_01`)
  liegen in Weltkoordinaten von drei Seiten auf (Meter pro Kachel). Holz (`weathered_brown_planks`) und Dächer
  (`clay_roof_tiles_02`, `roof_slates_03`) folgen den UVs, weil sie eine Richtung haben (UV-Maß der Stadt:
  Stein ~0,23, Holz ~0,31, Dach ~0,4 UV pro Meter).
- `city.gdshader`: jeder Block etwas anderer Ton, Fugen dunkler (AO des Scans), Moos auf Oberseiten, in
  Mulden und in Streifen an den Seiten (Wertrauschen im Shader), olivgrün.
- `moos`-Flächen der Stadt dunkler (vorher Rasengrün).
- Mauertexturen mit vielen kleinen Steinen (`rock_wall_10`, `castle_wall_slates`) wurden verworfen:
  jeder Block im Modell ist schon ein Stein, darauf wirken sie unruhig.
- Neue Texturen nach dem Hinzufügen einmal importieren: `--headless --path . --import`.

## Pro Bild: worauf achten
| Bild | Kern | Schritte |
|---|---|---|
| 01_city | warme Seitensonne, einzelne Dächer und Häuser lesbar, rostige Fessel | 1, 3, 5 |
| 02_sun | Gegenlicht mit Strahlen, dunkle Silhouette, leuchtende Fackeln | 1, 7 |
| 03_front | bemooste Felswand, Tiefe durch Nebel unten | 1, 3, 4 |
| 04_side | Steinbögen mit Moos, Blutfäden, Lichtfenster | 3, 4, 7 |
| 05_head | Schuppenfels, Turm, Wolken zwischen den Klippen | 2, 4, 6 |
| 06_whole | Wolkenmeer bis zum Horizont, grüne Kuppen | 1, 2, 4 |
| 07_stump | Wunde nass und detailliert, Klippen | 2, 4, 6 |
| 08_guts | Kette mit Rost und Moos, glänzende Därme | 3, 4, 6 |
| 09_ivy | Holzbretter, Mauersteine, hängender Efeu (wichtigstes Nahbild) | 3, 4, 5 |
| 10_start | Steinstufen mit Relief, hohes Gras, Bodennebel (erster Eindruck im Spiel) | 1, 3, 4, 5 |

## Grenzen
- Mindestens 60 FPS bei 1080p auf der RTX 4070 (bei Tobias vorher nachfragen, welche Karte).
  Hier gemessen wird auf einer RTX 5070 Ti, die etwa ein Drittel schneller ist: hier also über ~85 FPS bleiben.
- Dateien unter 100 MB pro Stück (GitHub), Texturgrößen im Blick behalten.
- Nach Schritt 1 und nach Schritt 4 dem Nutzer Vergleichsbilder zeigen, bevor es weitergeht.
- Läuft nebenbei ein Godot-Editor, sind die FPS-Werte des Vergleichswerkzeugs zu niedrig: Messungen ohne Editor machen.
- Nach Änderung an `chunk_import.gd`: `.godot/imported/*.glb-*` löschen und neu importieren.
