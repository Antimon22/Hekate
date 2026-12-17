# Plan: City of Life soll aussehen wie die 10 KI-Bilder

Stand 16.12.2026. Schritte 0 bis 4, 6 und 7 umgesetzt. Schritt 5 nur per Shader (Kanten, Fugen, Tiefe); neue Formen sind offen.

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
| 4 | Bewuchs: Gras auf Boden und Felsen, hängender Efeu, Büsche, Moospolster (MultiMesh mit Sichtweite) | `plants/`, `mountain/` | 01, 04-10 | 2 | fertig: Gras, Dickichte, Nebel in den Schluchten. Offen: hängender Efeu an den Pfeilern |
| 5 | Stadt-Formen in Blender: unregelmäßige Steine mit Fasen, Dachschindeln, Balken, Fensterrahmen, Geländer, Bretterstege. Wege, Kanäle, Treppenhöhen unverändert | `city2.py` (liegt bei Tobias unter `E:\MonsterFabrik\Gefesselter_Gott\skripte\`, hier nicht vorhanden) -> `giant/model/stadt.glb` | 01-05, 09, 10 | 3-4 | teilweise: Fasen, Fugen und abgestoßene Kanten im Shader. Fensterrahmen, Geländer, unregelmäßige Steine offen |
| 6 | Riese: Haut mit mehr Relief, nasse Innereien und Stumpf, Ketten rostig mit Glanz | `giant/detail.gdshader`, Texturen | 05-08, 10 | 2 | fertig (`detail`, `detail_vc`, `flesh`, `rust`) |
| 7 | Feinschliff: richtige Fackelflammen mit Licht, Blut glänzender, Leistung, Abschlussvergleich | alles | alle | 1-2 | fertig: `fire/`, Blutstrahl, SDFGI |

## Wie es gebaut ist (Schritte 3 bis 7)
- `chunk_import.gd` (`_mark_blocks`) markiert beim Import jede Blockseite der Stadt: CUSTOM0 = Lage auf der Seite
  und halbe Größe in Metern, TANGENT = längere Kante, COLOR = zwei Zufallszahlen und Dicke. Deshalb nach Änderungen
  (und einmal nach dem Holen dieses Stands) neu importieren; Godot macht das beim Öffnen des Projekts selbst.
- `ROUND` in `chunk_import.gd`: Stufen und Mauersteine bekommen beim Import runde, verschieden stark abgestossene Ecken, Beulen und Dellen (Radius, Feinheit, Tiefe); nur das Bild, nicht die Kollision.
- `CROOKED` in `chunk_import.gd`: Balken und Dachziegel sind leicht verdreht, verschoben und verbogen. Balken an Putzwänden
  bewegen sich nur entlang der Wand (`_against`), sonst versinken sie darin.
- `mountain/earth.png` (1 m pro Pixel, 1 cm pro Stufe): die Erde wölbt sich und steigt an jedem Pfeiler und jeder Treppe
  bis über die Unterkante. Gebacken mit `erde.py` (bei Tobias: `E:\MonsterFabrik\city_aaa\erde\`) aus `stadt.glb`.
- `giant/city.gdshader`: jeder Block sein eigenes Stück Textur, Tiefe nahe am Auge (Parallax bis 16 m), gerundete und
  abgestoßene Kanten, Fugen, Schmutzstreifen, nasse Stellen, Moos. Werte je Material: `CITY_MATS` in `gefesselter_gott.gd`.
- **Umbau nach Tobias' Bildern 3 bis 12 (16.12.2026).** Beim Import: `_cut_landing` (Plattformen über Treppen zurückgeschnitten),
  `BRIDGES`/`_bridges` (neun Stege von den Podesten zu den Häusern, Brüstung und Seitenrinne dort weg), `_clay` (Lehm in den
  Fugen der Häuser, nur Bild, nicht Kollision).
- `blood/`: Teiche in den flachen Gruben (`_ponds`; höchstens 1,55 m unter null, `POND`/`POND_FLOOR` in `mountain.gd`), Rinnsale dorthin
  (`_runnels`), Wasserfälle an allen offenen Rinnenenden. Farbe und Spiegelung gemeinsam in `blood/wet.gdshaderinc`.
- `player.smooth_steps` (nur in dieser Welt an): Figur und Kamera gleiten über Stufen. Die Spinne klettert jede Schräge bis
  senkrecht (Zustand `CLING` in `player/spider/spider_form.gd`). Das Portal zeigt sich nur noch, wenn man es ruft.
- Tests: `--bridgetest` (alle Stege hin und zurück, Ruckeln auf Treppen), `--walltest=<Ordner>` (Spinne an der Wand).
- `_arh`-Texturen = Verschattung, Rauheit, Höhe in einem Bild. `giant/tex/rauschen.png` = vier Sorten Rauschen für alle Shader.
- `giant/rust.gdshader` Ketten, `flesh.gdshader` Innereien und Stumpf, `detail.gdshader` Haut, `detail_vc.gdshader` Schuppen.
- `plants/meadow.gd`: je Pflanzenart eine MultiMesh-Kachel, rund um die Kamera wiederholt. Der Shader liest Höhe und
  Wuchs aus der Bodenkarte. **Nie außerhalb der Karte lesen** (`ground_at` prüft das): ohne die Prüfung hängte sich
  der Grafiktreiber gelegentlich auf (nvlddmkm 153).
- `fire/torches.gd`: ersetzt die Papierflammen des Modells durch brennende samt flackerndem Licht (bis 70 m).
- `look.gd`: Himmel als Umgebungslicht, dazu SDFGI (Licht, das von besonnten Wänden in den Schatten zurückfällt).
- Gemessen auf der RTX 4070, 1080p: langsamste Ansicht 09_ivy 80 FPS / 12,1 ms (vorher 71 FPS); Grenze 60 FPS.
- Treppentest 42 von 50 und Leitertest 26 von 27: gleich wie vor den Änderungen.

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

## Bild 13-15 (2026-12-16)

- **Blood on steps** (`blood/spill.gd`): a stream that would land half on the edge of a step is thrown a little differently so that it lands on it (`_fall`, `_on_edge`). The blood spreads over the treads cell by cell, hangs over the edges, gathers below; drops stick to the fronts. No bowl is dug at a stair (that made the first step too high).
- **Houses** (`houses/refit.gd` at import, `houses/furniture.gd` at run time): real stair, railing, bedsteads, Poly Haven furniture (CC0, `houses/models/LICENSES.md`). After a change of refit.gd delete `.godot/imported/stadt.glb-*` and import again. Missing boards can still be walked on.
- **Camera** (`player/camera_rig.gd`): the landing spring runs in small steps; below 13 FPS it threw the camera up.
- Tests: `--housetest` (33 of 33 stairs, camera at 60 to 4 FPS), `--stairtest` 42/50 (the rest walk past it on purpose), `--bridgetest` 18/18, `--laddertest` 26/27 up and down. Run them with `--profile=main`; otherwise the last chosen figure is used.

## Bild 16-33 (2026-12-17)

- **Wound** (`wound/`): `tools/make_wound.py` closes the gap between skin and guts with a rolling ball and writes `wound.glb` and `wound.bin` (where nothing grows). `chunk_import.gd` `_strip_wound` takes moss and scales off there (mind `mi.transform`: those models are turned). `wound.gd` is `@tool` only because the import uses its class `Bare`.
- **Hand** (`hand/`): the free hand closes to a fist, bangs and sends out a wave; who stands on it is carried. The little finger is a copy of the ring finger. Sounds: `tools/make_hand_sounds.py` (synthetic, crumbling stone; `fist_bang.wav` is only made if missing).
- **Doves** (`doves/`, CC0): they circle the halo, sit on it and flee from crows.
- **Veins** (`veins/`) lie on the walls and pulse. **Caves** (`caves/`): a passage with candles and a cave; `hollows.gd` cuts the skin.
- **Torches** (`fire/torch_iron.gd`) hang on iron brackets close to the wall.
- **Bridges** (`bridge_ends.gd`): ends, railings and stairs that were in each other's way; stairs that ended in the air reach the ground.
- **Loose stones** (`loose_blocks.bin`): stones that hung in the air fall onto the slope at import or are left out.
- Tests: `--handtest`, `--dovetest` ok; `--bridgetest` 18/18, `--stairtest` 42/50, `--laddertest` 24/25, `--housetest` 33/33. Ten views at 1080p, RTX 4070: 61 to 133 FPS (slowest 09_ivy). Co-op not tested.
- After a pull on another PC: delete `.godot` and import again.
