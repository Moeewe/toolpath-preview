# Update-Server: Versionen, Nachrichten, Formate

Wie bei den anderen Apps (Abnicken `docs/APP-SERVER.md`): eine statische Datei auf dem eigenen Webspace,
keine Datenbank, kein PHP.

**Adresse:** `https://parametricsolutions.de/apps/toolpath-preview/status.json`
(Vorlage: [`status.json`](status.json) in diesem Ordner). Hochladen macht Moritz.

## Was die App tut

- Aus, bis man im Willkommensfenster einmal „Ja, nachfragen“ klickt. Umschalten im Menü Toolpath Preview ›
  „Täglich nach Updates und Nachrichten fragen“. „Nach Updates suchen …“ fragt sofort, auch wenn es aus ist.
- Dann höchstens einmal am Tag ein `GET` auf die Datei, ohne Cookies, mit `User-Agent: ToolpathPreview/<Version>`.
  Sonst geht nichts mit: keine Kennung, nichts über die Dateien.
- Eine neue Version und die Nachrichten stehen oben im Willkommensfenster (Menü Fenster › Willkommen).
  Nachrichten lassen sich ausblenden. Installiert wird nichts: „Laden …“ öffnet den Download im Browser.
- Formate aus der Datei landen in `~/Library/Application Support/Toolpath Preview/Server Formats/` und gelten
  sofort für Leertaste, Finder-Symbole und App. Sie kommen nach den eingebauten Lesern und nach den eigenen
  Formaten der Leute: neue Endungen ja, eine bekannte Endung übernehmen nie. Fällt ein Format aus der Datei,
  löscht die App es beim nächsten Abruf.
- Nur die App geht ins Netz. Die Quick-Look-Erweiterungen haben keine Netzberechtigung.
- Kein Server, kaputte Datei, kein Netz: die App arbeitet wie immer, ohne neuen Versuch.

## Format von status.json

Alle Felder dürfen fehlen. Texte englisch, mit `…DE` die deutsche Fassung (fehlt sie, kommt die englische).

```json
{
  "version": "1.2.0",
  "downloadURL": "https://github.com/Moeewe/toolpath-preview/releases/download/v1.2.0/Toolpath-Preview.dmg",
  "notes": "Own formats from the server.",
  "notesDE": "Eigene Formate vom Server.",
  "messages": [
    {
      "id": "2027-01-spenden",
      "title": "Toolpath Preview is free",
      "titleDE": "Toolpath Preview ist kostenlos",
      "text": "If it saves you time, a small donation keeps it going.",
      "textDE": "Spart es dir Zeit, hält eine kleine Spende es am Laufen.",
      "url": "https://parametricsolutions.de/…",
      "linkTitle": "Donate …",
      "linkTitleDE": "Spenden …",
      "minVersion": "1.2.0",
      "maxVersion": "9.9.9",
      "from": "2027-01-01",
      "until": "2027-03-31"
    }
  ],
  "formats": [
    {
      "file": "Example robot format.json",
      "format": { "name": "Example robot format", "extensions": ["tpdemo"], "comment": [";"],
                  "moves": [ { "match": "^E (?<x>\\S+) (?<y>\\S+) (?<z>\\S+)", "work": true } ] }
    }
  ]
}
```

- `version`, `downloadURL`, `notes`: setzt `release.sh` beim Release (Version und Link; Nachrichten und Formate
  bleiben). Die Datei danach hochladen, erst wenn das GitHub-Release steht.
- `messages[].id` bleibt je Nachricht gleich, sonst kommt eine ausgeblendete wieder. `from`/`until` als
  `JJJJ-MM-TT`, `minVersion`/`maxVersion` schließen ein. Links nur `https`.
- `formats[].format` ist genau das, was sonst als JSON im Formate-Ordner liegt ([FORMATS.de.md](../FORMATS.de.md)).
  `file` ist der Dateiname dort.

Vor dem Hochladen prüfen: `python3 -m json.tool server/status.json`. Eine Datei, die nicht gelesen werden kann,
ändert in der App nichts (die letzte gute bleibt).
