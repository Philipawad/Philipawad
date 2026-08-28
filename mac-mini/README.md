# Mac mini → snabb hemmaserver för Claude, Home Assistant och Python

En komplett verktygslåda som förvandlar den oanvända Mac minin i sovrummet till
en snabb, alltid-på hemmaserver som **bara** kör det den ska:

- **Claude Code** – jobba med Claude direkt på minin, från vilken dator som helst
- **Home Assistant** – i Docker, startar automatiskt, nås på `http://macmini.local:8123`
- **Dina Python-program** – ordnad arbetsyta med `uv`, mall för att köra program som tjänster

Dessutom: bortstädat skräp, serveranpassade energiinställningar, synlig i
nätverket och smidigt arbetsflöde mellan alla datorer och din Raspberry Pi.

## Kom igång (5 minuter vid tangentbordet, resten sköter skripten)

Öppna **Terminal** på Mac minin (eller ssh:a in om SSH redan är på) och kör:

```bash
git clone https://github.com/Philipawad/Philipawad.git ~/Philipawad
cd ~/Philipawad/mac-mini
./setup.sh
```

Menyn guidar dig genom stegen i ordning. Välj `a` för att köra hela flödet.

> Har minin ingen git? Kör `xcode-select --install` först (en ruta dyker upp),
> eller ladda ner repot som ZIP från GitHub.

## Vad de olika stegen gör

| Steg | Skript | Gör | Risk |
|---|---|---|---|
| 1 | `01-audit.sh` | Inventerar allt: disk, minne, startprogram, stora filer. Sparar rapport i hemkatalogen. | Ingen – bara läser |
| 2 | `02-cleanup.sh` | Städar cachar, loggar, gamla Homebrew/Docker-rester, Time Machine-ögonblicksbilder. | Torrkörning som standard, frågar per steg, rör aldrig dina filer |
| 3 | `03-optimize.sh` | Serverläge: sover aldrig, autostart efter strömavbrott, säkerhetsuppdateringar automatiskt, animationer av, genomgång av startprogram. | Allt går att ångra (lathund skrivs ut) |
| 4 | `04-network.sh` | Namnet `macmini.local`, SSH, Skärmdelning, brandvägg, Wake on LAN. | Låg |
| 5 | `05-stack.sh` | Installerar Homebrew, git, Python + uv, node, tmux, Claude Code, Colima/Docker och Home Assistant. Allt startar automatiskt vid omstart. | Låg, kan köras om |
| 6 | `06-remote.md` | Guide: jobba mellan alla datorer och Pi:n (SSH-nycklar, VS Code, tmux, Syncthing, VNC). | Läsning |
| 7 | `07-maintenance.sh` | Automatisk veckostädning (söndagar 04:00): uppdaterar, rensar, håller HA aktuell. | Låg |

## Tre saker skripten inte kan göra åt dig

1. **Automatisk inloggning** – slå på i Systeminställningar → Allmänt →
   Användare och grupper. Krävs för att allt ska starta av sig självt efter
   omstart när ingen skärm/tangentbord är inkopplat.
2. **FileVault av** – Systeminställningar → Integritet och säkerhet. Med
   FileVault på fastnar en huvudlös server på lösenordsskärmen efter
   strömavbrott.
3. **Fast IP-adress** – gör en DHCP-reservation i routern så att
   `macmini.local` alltid går att nå även från enheter utan mDNS.
   (`04-network.sh` skriver ut MAC-adressen du behöver.)

## Vanliga frågor

**Måste jag köra allt på en gång?** Nej. Varje skript är fristående och kan
köras om hur många gånger som helst.

**Jag har redan Home Assistant på min Pi – tappar jag allt?** Nej. Gör en
säkerhetskopia i gamla HA (Inställningar → System → Säkerhetskopior), ladda ner
den, och välj "Återställ från säkerhetskopia" när nya HA startar första gången.
Pi:n kan sedan användas till annat.

**Något gick fel / jag ångrar mig.** `03-optimize.sh` skriver ut en
ångra-lathund, avstängda startprogram säkerhetskopieras till
`~/macmini-avstangda-startprogram`, och inget skript raderar dina egna filer.

**Hur uppdaterar jag verktygslådan?** `cd ~/Philipawad && git pull`

## Filerna

```
mac-mini/
├── setup.sh                  ← börja här
├── 01-audit.sh               inventering (läser bara)
├── 02-cleanup.sh             städning (torrkörning som standard)
├── 03-optimize.sh            serveroptimering
├── 04-network.sh             nätverk och delning
├── 05-stack.sh               Claude + Home Assistant + Python
├── 06-remote.md              guide: jobba mellan datorerna och Pi:n
├── 07-maintenance.sh         veckounderhåll
├── homeassistant/
│   └── docker-compose.yml    Home Assistant-konfiguration
├── launchd/
│   ├── com.philipawad.maintenance.plist        schemaläggning av underhållet
│   └── com.philipawad.pythonapp.plist.mall     mall: Python-program som tjänst
└── lib/
    └── common.sh             gemensamma funktioner
```
