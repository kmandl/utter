# Utter

**Kostenlose, quelloffene Speech-to-Text-Lösung für den Mac: Taste halten, sprechen, loslassen – dein Text erscheint in jeder App.**

[English](README.md) · Deutsch

Utter läuft in der Menüleiste. Es nimmt auf, solange du eine Taste hältst, wandelt deine Sprache mit der kostenlosen Spracherkennung von Groq in Text um, räumt ihn auf (Füllwörter, Satzzeichen, „ähm“) und fügt ihn an der Cursorposition ein. Das funktioniert in jeder App.

## Bedienung

| Was du tust | Was passiert |
|---|---|
| Taste halten, sprechen, loslassen | Der Text wird am Cursor eingefügt |
| Taste zweimal tippen | Freihändig: weitersprechen, ohne etwas zu halten |
| Taste noch einmal tippen oder auf die Leiste klicken | Beenden und einfügen |
| `Esc` drücken | Abbrechen, es wird nichts eingefügt |
| Im Leerlauf auf die Leiste klicken | Freihändig starten |

„Die Leiste“ ist die kleine Leiste unten in der Mitte des Bildschirms: Sie zeigt beim Sprechen eine Wellenform und beim Verarbeiten drei Punkte.

Eine Aufnahme darf bis zu **10 Minuten** lang sein; danach beendet Utter sie automatisch und fügt den Text wie gewohnt ein.

- **Terminals** (Terminal, iTerm2, Warp, kitty, Ghostty, Alacritty, WezTerm, Hyper): Zeilenumbrüche werden zu Leerzeichen, damit nichts versehentlich ausgeführt wird.
- **App gewechselt?** Ist eine andere App vorne, wenn der Text fertig ist, fügt Utter ihn nicht ein. Nutze dann **Letzten Text kopieren** in der Menüleiste.

Standardmäßig ist es die Taste **fn / 🌐**. In der Menüleiste kannst du unter **Taste** wechseln: fn / 🌐, Rechte ⌥ Wahltaste, Rechte ⌘ Befehlstaste oder Control + ⌥.

### Modi

Während der Aufnahme (Taste gehalten oder freihändig) ändert ein kurzes Antippen einer Zusatztaste, was Utter einfügt. Die Leiste zeigt den aktiven Modus neben der Wellenform.

- **⇧ Umschalttaste antippen → Prompt:** Deine Gedanken werden zu einer klaren Anfrage an einen KI-Assistenten (Ziel, Kontext, Anforderungen, Gewünschtes Ergebnis), in der Sprache, in der du gesprochen hast.
- **⌥ Wahltaste antippen → Übersetzen** in die Sprache, die du in der Menüleiste unter **Übersetzen nach** gewählt hast (English, Deutsch, Español, Français, Italiano). Ist deine Taste die rechte ⌥, tippst du stattdessen **⌃ Control**; bei Control + ⌥ gibt es nur Prompt.
- Dieselbe Taste noch einmal antippen = zurück zu normal; jede neue Aufnahme beginnt normal.

Die Modi nutzen dieselbe Verarbeitung bei Groq wie das Aufräumen (auch wenn **Text aufräumen** aus ist); der Text geht nur an Groq, wie beim Aufräumen.

### Kein Internet?

Erreicht Utter Groq nicht (kein Internet, Groq ausgelastet oder API-Key ungültig), geht deine Aufnahme **nicht verloren**: Sie wird auf deinem Mac in `~/Library/Application Support/Utter/Pending` gespeichert, und die Leiste weist darauf hin (z. B. „Offline – Aufnahme gespeichert“). Bist du wieder online, erinnert Utter dich daran, sendet aber nichts von selbst. Klick in die App, in die der Text soll, und wähle in der Menüleiste **Gespeicherte Aufnahmen senden**: Die Texte werden dort gemeinsam eingefügt, die älteste zuerst. Gespeicherte Aufnahmen werden nach dem Senden gelöscht, spätestens nach 7 Tagen, oder sofort über **Gespeicherte Aufnahmen löschen**.

Ohne Verbindung speichert Utter die Aufnahme sofort, statt zu warten. Solange eine Aufnahme noch verarbeitet wird, zeigt die Leiste das an, und eine neue Aufnahme kann noch nicht starten.

## Voraussetzungen

- macOS 12 oder neuer, Intel oder Apple-Chip
- Ein kostenloses [Groq](https://console.groq.com)-Konto (für den API-Key)
- Nur wenn du selbst baust (Variante B und C): Apples Command Line Tools, `xcode-select --install`

## Installation

### Variante A: herunterladen (am einfachsten)

1. Lade **Utter-x.y.z.dmg** vom [neuesten Release](https://github.com/kmandl/utter/releases/latest) herunter.
2. Öffne die Datei und zieh **Utter** in **Programme**.
3. Starte Utter. Das Einrichtungsfenster führt dich durch den Rest.

Die App ist mit einer Developer ID signiert und von Apple notarisiert, macOS öffnet sie also ohne Sicherheitswarnung (macOS fragt nur einmal nach, ob du eine aus dem Internet geladene App öffnen willst).

### Variante B: mit Claude Code (baut aus dem Quelltext)

Gib in Claude Code ein:

```
/plugin marketplace add kmandl/utter
/plugin install utter@utter
```

Sag dann zu Claude: **Installier mir Utter** (oder auf Englisch: **Install Utter**). Den Rest erledigt ihr gemeinsam.

### Variante C: im Terminal (baut aus dem Quelltext)

1. Nur falls die Command Line Tools noch fehlen: `xcode-select --install` ausführen, im geöffneten Fenster auf **Installieren** klicken und **warten, bis die Installation fertig ist**.
2. Danach klonen und bauen:

```bash
git clone https://github.com/kmandl/utter.git ~/utter && cd ~/utter && ./build.sh
```

Das Skript baut Utter, installiert es nach `~/Applications/Utter.app` (oder ersetzt ein vorhandenes `/Applications/Utter.app`, damit es immer nur eine Kopie gibt) und startet es.

**Nur beim ersten Bauen:** Das Skript legt in deinem Anmelde-Schlüsselbund einen Signaturschlüssel samt Zertifikat namens „Utter Local Signing“ an. Damit bleiben die Berechtigungen, die du Utter gibst, bei späteren Neubauten und Updates erhalten. macOS fragt einmal nach deinem Mac-Anmeldepasswort, um dem Zertifikat zu vertrauen, und fragt eventuell „codesign möchte den Schlüssel verwenden“: Mit **Immer erlauben** nutzen spätere Builds den Schlüssel ohne Nachfrage; **Erlauben** ist die strengere Wahl und fragt bei jedem Build erneut. Wenn du Utter nicht selbst bauen musst, nimm lieber den Download (Variante A), der all das nicht braucht.

## Erste Einrichtung

Beim ersten Start führt dich ein Einrichtungsfenster durch vier Schritte (du kannst es jederzeit in der Menüleiste über **Einrichtung …** wieder öffnen):

1. **Groq-API-Key.** Klick auf **Key holen**, melde dich bei Groq an, erstelle einen Key, füge ihn in Utter ein und klick auf **Speichern**. Das ist kostenlos.
2. **Mikrofon.** Klick auf **Erlauben**, wenn macOS fragt.
3. **Bedienungshilfen.** Utter braucht sie, um deine Taste zu erkennen und Text in andere Apps einzufügen. Klick auf **Einstellungen öffnen** und schalte Utter unter Datenschutz & Sicherheit › Bedienungshilfen ein.
4. **Sprechtaste.** Wähle die Taste, die du beim Sprechen hältst (Standard: fn / 🌐).

Das Fenster hat also vier Zeilen: Key, Mikrofon, Bedienungshilfen, Sprechtaste.

**macOS 12 (Monterey):** Dort heißt die App „Systemeinstellungen“ und die Pfade lauten „Systemeinstellungen › Sicherheit & Datenschutz“ statt „Systemeinstellungen › Datenschutz & Sicherheit“.

### Wenn du die fn / 🌐-Taste benutzt

macOS öffnet bei 🌐 eventuell die Emoji-Auswahl oder wechselt die Eingabequelle. Stell in den Systemeinstellungen › Tastatur **🌐-Taste drücken für** auf **Keine Aktion**. Im Einrichtungsfenster gibt es dafür den Knopf **Tastatur-Einstellungen öffnen**.

## Aktualisieren

**Heruntergeladene Version:** Lade die neueste DMG von der [Release-Seite](https://github.com/kmandl/utter/releases/latest) und ersetze die App in Programme. Einstellungen und Berechtigungen bleiben erhalten.

**Selbst gebaut:**

```bash
cd ~/utter && ./update.sh
```

Das holt die neueste Version und baut neu. Falls du Dateien im Ordner geändert hast, sichere oder verwirf die Änderungen vorher.

## Kosten und Limits

Utter ist kostenlos, ebenso der kostenlose Tarif von Groq. Stand Dezember 2026 (Limits können sich ändern; deinen aktuellen Verbrauch siehst du auf [console.groq.com](https://console.groq.com)):

- **Spracherkennung:** etwa 2.000 Aufnahmen und etwa 8 Stunden Audio pro Tag
- **Text aufräumen, Prompt und Übersetzen:** grob 200 Diktate pro Tag und Modell (jedes Modell hat ein eigenes Tageskontingent)

Die Stufe wählst du in der Menüleiste unter **Text aufräumen** (Aus, Qualität, Schnell). Ist das Kontingent von „Qualität“ aufgebraucht, wechselt Utter automatisch zu „Schnell“. Ist auch das aufgebraucht, fügt es den rohen erkannten Text ein.

## Datenschutz

- Utter sendet Folgendes zur Verarbeitung an Groq (`api.groq.com`): dein **Audio**, den **erkannten Text**, den **Namen der vordersten App** (damit das Aufräumen zum Kontext passt), deine **Spracheinstellung** (falls nicht auf automatisch) und die **Begriffe aus deinem Wörterbuch** (als Hinweise für Erkennung und Aufräumen). Siehe die Datenschutzerklärung von Groq auf [groq.com](https://groq.com).
- Aufnahmen werden **direkt nach der Verarbeitung von deinem Mac gelöscht**. Übrig gebliebene temporäre Aufnahmen (z. B. nach einem Absturz) werden beim nächsten Start entfernt.
- Ausnahme: Kann eine Aufnahme nicht gesendet werden (kein Internet, Groq ausgelastet, Key ungültig), bleibt sie **lokal gespeichert** in `~/Library/Application Support/Utter/Pending` (nur für deinen Benutzer lesbar), bis du sie sendest, aber **höchstens 7 Tage**. **Gespeicherte Aufnahmen löschen** in der Menüleiste entfernt sie sofort.
- Zum Einfügen legt Utter den Text kurz in die Zwischenablage, markiert als privat für diesen Mac und vorübergehend (so übergehen ihn sauber programmierte Zwischenablage-Manager und die universelle Zwischenablage), und stellt danach deine vorherige Zwischenablage wieder her.
- Dein API-Key liegt im **macOS-Schlüsselbund** (Dienst `com.kmandl.utter`), nie in einer Datei.
- Keine Nutzungsstatistik, kein Tracking; außer der Groq-API wird kein Server kontaktiert.
- Utter ist ein Werkzeug, das du selbst mit deinem eigenen Groq-Konto betreibst; der Autor erhält und verarbeitet keine deiner Daten. **Beruflich im Einsatz?** Prüfe vor dem Diktieren vertraulicher Informationen oder personenbezogener Daten Dritter, ob du diese an Groq übermitteln darfst.

## Haftungsausschluss

**Haftungsausschluss:** Utter wird ohne jegliche Gewährleistung bereitgestellt; die Nutzung erfolgt auf eigene Gefahr. Du bist selbst dafür verantwortlich, was du diktierst und an Drittdienste (Groq) sendest, und für die Einhaltung geltender Gesetze und Vorgaben deines Arbeitgebers. Siehe [LICENSE](LICENSE).

## Probleme lösen

- **Die Taste tut nichts.** Prüfe, ob Utter in den Systemeinstellungen unter Datenschutz & Sicherheit › Bedienungshilfen eingeschaltet ist. Die Menüleiste zeigt „Bedienungshilfen-Zugriff fehlt“, wenn nicht. Mit **Bedienungshilfen-Einstellungen öffnen …** kommst du direkt dorthin.
- **Die Emoji-Auswahl erscheint.** Stell „🌐-Taste drücken für“ in den Systemeinstellungen › Tastatur auf „Keine Aktion“.
- **„API-Key ungültig“.** Gib den Key über **Einrichtung …** in der Menüleiste neu ein.
- **macOS fragt nach jedem Neubau erneut nach den Bedienungshilfen.** Das Signatur-Zertifikat konnte nicht eingerichtet werden und der Build ist auf eine Ad-hoc-Signatur ausgewichen. Starte `./build.sh` erneut und bestätige die Passwort- und Schlüsselbund-Abfragen. Meldet der Build, dass das Zertifikat nicht nutzbar ist, lösch es wie unter Deinstallieren beschrieben und baue erneut.

## Deinstallieren

1. Utter in der Menüleiste beenden (**Utter beenden**).
2. Die App löschen: `/Applications/Utter.app` (heruntergeladene Version) und/oder `~/Applications/Utter.app` (selbst gebaut). Prüfe beide Orte.
3. Optional aufräumen:
   - `~/Library/Application Support/Utter` löschen (dein Wörterbuch und, im Ordner `Pending` darin, offline gespeicherte Aufnahmen).
   - In der Schlüsselbundverwaltung den Eintrag `com.kmandl.utter` (dein API-Key) löschen.
   - Nur wenn selbst gebaut: den lokalen Signaturschlüssel samt Zertifikat im Terminal löschen mit `security delete-identity -c "Utter Local Signing" ~/Library/Keychains/login.keychain-db`.
   - Utter in den Systemeinstellungen unter Datenschutz & Sicherheit › Bedienungshilfen und in der Mikrofon-Liste (dort unter „Mikrofon“) entfernen.
   - Falls aktiviert: Utter in den Systemeinstellungen › Allgemein › Anmeldeobjekte entfernen.

## Lizenz

[MIT](LICENSE), Copyright (c) 2026 kmandl.
