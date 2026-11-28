# Jelly Harbor

Ein Roblox-Spiel über **Glibbs**: wackelige, halbdurchsichtige Wackelpudding-Wesen, die in einer
Hafenstadt auf einer Insel Jobs erledigen, Perlen verdienen und sich davon Fahrzeuge kaufen.

## Was schon drin ist

- **Hafeninsel**: Meer, Strand, Wiese, Ringstraße, Marktplatz mit Brunnen, 11 Häuser mit Briefkästen,
  Post, Fischmarkt, Leuchtturm mit drehendem Licht, Hafen mit Stegen und Booten, Bäume, Laternen,
  Tag-Nacht-Wechsel. Die Welt wird beim Spielstart per Skript gebaut (Ordner `Workspace.Welt`).
- **Glibb-Figur**: blauer Gelee-Tropfen mit Glubschaugen und Luftblasen. Wackelt beim Laufen nach,
  quetscht sich beim Landen platt.
- **Umplumpsen**: Mit `R` fällt man um (Ragdoll). Nach einem Sturz aus großer Höhe passiert das von selbst.
- **Perlen**: Anzeige oben links und in der Spielerliste. Werden im DataStore gespeichert.
- **Job Bauch-Kurier**: An der Post annehmen, das Paket wird verschluckt. Zum angezeigten Haus bringen.
  Wer umplumpst, verliert das Paket und muss es aufheben. 40 Perlen, +20 bei Lieferung unter 90 Sekunden.

## Einrichtung (einmalig)

Du brauchst: Roblox Studio, [GitHub Desktop](https://desktop.github.com/) und Rojo.

1. **Projekt auf den Rechner holen**
   GitHub Desktop öffnen → *File* → *Clone repository* → `udo74-z/jelly-harbor` auswählen → *Clone*.
   Merke dir den Ordner (z. B. `Dokumente\GitHub\jelly-harbor`).

2. **Rojo herunterladen**
   Auf [github.com/rojo-rbx/rojo/releases](https://github.com/rojo-rbx/rojo/releases) beim neuesten
   Release die Datei für dein System laden (Windows: `...-windows-x86_64.zip`, Mac: `...-macos-...zip`).
   Entpacken und die Datei `rojo` bzw. `rojo.exe` in den Projektordner legen.

3. **Rojo-Plugin für Studio installieren**
   Im Projektordner ein Terminal öffnen
   (Windows: im Explorer in die Adresszeile `powershell` tippen und Enter, Mac: Rechtsklick auf den Ordner →
   *Neues Terminal beim Ordner*) und eingeben:

   ```
   ./rojo plugin install
   ```

   (Mac: vorher einmal `chmod +x rojo` eingeben.)

   Danach Roblox Studio neu starten. Oben im Reiter *Plugins* gibt es jetzt **Rojo**.

4. **Spiel in Studio anlegen**
   In Studio eine neue **Baseplate** erstellen und speichern bzw. veröffentlichen.
   Unter *Spieleinstellungen* → *Sicherheit* → **Studio-Zugriff auf API-Dienste aktivieren** einschalten
   (sonst werden Perlen beim Testen nicht gespeichert).
   Unter *Spieleinstellungen* → *Avatar* muss **R15** eingestellt sein (Standard).

## Jedes Mal beim Arbeiten

1. In GitHub Desktop auf **Fetch origin** bzw. **Pull origin** klicken, damit du die neueste Version hast.
2. Im Projektordner im Terminal starten:

   ```
   ./rojo serve
   ```

   Das Fenster offen lassen.
3. In Studio: *Plugins* → *Rojo* → **Connect**. Die Skripte erscheinen unter
   `ServerScriptService.Server`, `StarterPlayer.StarterPlayerScripts.Client` und `ReplicatedStorage.Shared`.
4. **Play** drücken. Die Insel wird beim Start gebaut.

Ändert sich der Code auf GitHub, holst du ihn mit GitHub Desktop, und Rojo überträgt ihn sofort ins offene Studio.

**Wichtig:** Skripte nicht direkt in Studio ändern, sondern hier im Repository. Rojo überschreibt Änderungen in
Studio. Eigene Bauten in Studio außerhalb des Ordners `Welt` bleiben erhalten.

## Steuerung

| Taste | Aktion |
| --- | --- |
| WASD / Leertaste | Laufen / Springen |
| E | Job annehmen, Paket abliefern oder aufheben |
| R | Umplumpsen |

## Aufbau des Codes

```
src/
  shared/Config.luau          Farben, Löhne, Physik-Werte (hier am besten zuerst rumprobieren)
  server/Main.server.luau     Startpunkt auf dem Server
  server/WorldBuilder.luau    Baut die Insel
  server/Glibb.luau           Verwandelt Spieler in Glibbs
  server/Ragdoll.luau         Umfallen und Aufstehen
  server/PlayerData.luau      Perlen speichern und laden
  server/CourierJob.luau      Job Bauch-Kurier
  client/Main.client.luau     Startpunkt auf dem Client, Tasten, harte Landung
  client/Wackeln.luau         Gelee-Wackeln und Platt-Quetschen
  client/Hud.luau             Anzeige: Perlen, Job-Hinweis, Meldungen, Zielmarkierung
```

## Nächste Schritte

- Fahrzeuge: Glibber-Roller und Mini-Flitzer, Autohaus
- Jobs: Fischmarkt-Helfer, Leuchtturm-Putzer (die Fenster am Leuchtturm sind schon markiert)
- Speichern mit Session-Lock (z. B. ProfileStore), sobald es Handel oder Käufe gibt
