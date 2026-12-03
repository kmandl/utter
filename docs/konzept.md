# Konzept: Utter – Open-Source-Diktat für den Mac

Stand: 2026-12-02 · freigegeben von kmandl

## Ziel

Utter ist eine kostenlose, quelloffene Speech-to-Text-Lösung für den Mac, die in jeder App funktioniert:
Taste halten, sprechen, loslassen – der Text steht da, wo der Cursor ist. Man braucht nur einen eigenen,
kostenlosen Groq-API-Key.

Andere Produkte werden in Anleitung und Repository-Beschreibung nicht genannt; Utter steht als
eigenständiges Werkzeug da.

## Bewusst nicht dabei

- Kein Abo, keine Konten außer dem eigenen Groq-Key
- Keine fertig gebaute App zum Download (macOS blockiert nicht beglaubigte Downloads; Beglaubigung kostet 99 $/Jahr)
- Keine Offline-Erkennung (evtl. später)
- Keine Windows-/Linux-Version

## Entschieden

- Name: **Utter**
- Native Mac-App in Swift (nur so ist „Taste halten“ mit fn möglich); Grundlage ist ein funktionierender Prototyp
- Öffentliches GitHub-Repository `kmandl/utter`, neu angelegt (keine alte Historie); andere Repos bleiben privat
- Jeder baut die App auf dem eigenen Mac selbst – per Terminal (`git clone` + `./build.sh`) oder per Claude-Skill
- Erkennung: Whisper large-v3 über Groq · Aufräumen: Llama über Groq
- API-Key liegt im Schlüsselbund, nie im Code

## Umfang der ersten Version (alle freigegeben)

1. **Zweisprachige Oberfläche** – Englisch/Deutsch automatisch nach Systemsprache
2. **Taste wählbar** – fn (Standard), rechte ⌥, rechte ⌘ oder Control+⌥
3. **Töne standardmäßig aus** – im Menü einschaltbar
4. **Aufräum-Modell wählbar** – „Qualität“ (llama-3.3-70b-versatile) oder „Viel“ (llama-3.1-8b-instant); bei erreichtem Tageslimit automatisch aufs kleine Modell, sonst Rohtext
5. **Einrichtungs-Assistent** beim ersten Start – API-Key, Mikrofon, Bedienungshilfen, Hinweis auf die fn-Einstellung von macOS
6. **Feste lokale Signatur** – `build.sh` legt einmalig ein lokales Zertifikat an; Berechtigungen bleiben nach Updates erhalten
7. **Update-Befehl** `./update.sh` – `git pull` + neu bauen
8. **Anleitung** Englisch (`README.md`) + Deutsch (`README.de.md`)
9. **MIT-Lizenz + Datenschutz-Hinweis** – an Groq gehen nur Audio, erkannter Text, Name der vordersten App und Wörterbuch-Begriffe; Aufnahmen werden lokal sofort gelöscht
10. **Claude-Skill + Claude-Code-Plugin** – `/plugin marketplace add kmandl/utter`, danach „Install Utter“ / „Installier mir Utter“

## Bedienung (unverändert vom Prototyp)

- Taste halten → sprechen → loslassen = einfügen
- Taste 2× tippen = freihändig; 1× tippen oder Klick auf die Leiste = fertig; Esc = abbrechen
- Kleine Leiste unten mittig: Wellenform beim Sprechen, drei Punkte beim Verarbeiten
- Menüleisten-Symbol: Einstellungen, Wörterbuch, letzter Text, Autostart

## Aufbau

```
utter/
├── Sources/
│   ├── Core/                        Logik ohne AppKit (testbar)
│   └── App/                         App-Code (AppKit)
├── Tests/                           Unit-Tests für Sources/Core
├── test.sh                          Tests bauen und ausführen
├── build.sh                         bauen + signieren + installieren
├── update.sh                        aktualisieren
├── Info.plist
├── README.md / README.de.md
├── LICENSE                          MIT
├── docs/konzept.md
├── .claude-plugin/marketplace.json  Claude-Code-Plugin-Katalog
└── plugins/utter/                   Plugin mit Skill „utter-install“
```

## Dem Umsetzer überlassen

Code-Details, Aussehen des Assistenten (im Stil der bestehenden Leiste), Texte der Anleitung.
