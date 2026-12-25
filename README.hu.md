# FCP Backup

Automatikus biztonsági mentés a Final Cut Pro library-kről Google Drive-ra, Dropboxba, külső meghajtóra vagy bármilyen mappába, vágás közben.

*[English](README.md)*

A Final Cut Pro nem tud felhőbe szinkronizált mappában lévő library-t megnyitni. Az FCP Backuppal a gyors helyi lemezen dolgozol, a választott mappába pedig visszaállítható másolat kerül, médiával együtt.

- **A Final Cut Próval együtt fut.** Amíg nyitva van, 5 percenként ment, kilépés után pedig még egyszer. Egyébként nem fut időzítő.
- **A médiát is menti.** A csak hivatkozott fájlt is, például a Downloadsból behúzott hangot.
- **Megőrzi a változatokat.** Az utolsó 12-t, plusz 14 korábbi nap utolsó mentését.
- **Csak az újat másolja.** A médiát egyszer, a projektadatokat csak változáskor.
- **Nem módosítja a library-ket.** Csak olvassa őket.

## Mi kell hozzá

- macOS és Final Cut Pro (egyszeri vásárlás, Creator Studio vagy próbaverzió)
- [CommandPost](https://commandpost.fcp.cafe), aminek futnia kell, hogy legyen mentés (a saját feltételeit az oldalán találod)

## Telepítés

1. Töltsd le a repót (**Code > Download ZIP**), és csomagold ki.
2. Nyisd meg a Terminalt, írd be: `bash ` (szóközzel), húzd az ablakba az `Install.command` fájlt, és nyomj Entert.
3. Nyisd meg a Final Cut Prót, és válaszd ki a célmappát, amikor kéri. Ha a macOS engedélyt kér a mappához, fogadd el.
4. Kapcsold be a CommandPostban, hogy bejelentkezéskor elinduljon.

Frissítéshez töltsd le az új verziót, és futtasd újra a telepítőt. Eltávolítani ugyanígy, az `Uninstall.command` fájllal tudod. A mentések megmaradnak.

## Használat

Amíg a Final Cut Pro nyitva van, a menüsorban egy **FCP** menü látszik. A menü nyelve a macOS nyelvét követi (magyar vagy angol).

| Ikon | Jelentés |
|---|---|
| ✓ | Minden rendben |
| ↻ | Mentés vagy visszaállítás folyik |
| ⏸ | Az automatikus mentés ki van kapcsolva |
| ⚠︎ | Nincs célmappa, vagy gond volt az utolsó mentéssel. Részletek: **Napló megnyitása** |

A menüből azonnal menthetsz, szüneteltethetsz, átállíthatod a gyakoriságot és a célmappát, és visszaállíthatsz.

Az első mentés minden médiát átmásol, ezért sokáig tarthat. Felhőmappánál a média a feltöltésig átmenetileg még egyszer helyet foglalhat a Macen.

## Visszaállítás

1. Válaszd a **Mentés visszaállítása…** pontot, és jelölj ki egy `.tar.gz` fájlt az `FCP Backup/<library>/Projects` mappából. A neve a mentés dátuma és ideje. (1.0 előtti mentésnél a mappa `FCP mentés/<library>/Projektek`.)
2. Válassz egy helyi mappát, ami nem szinkronizál felhőbe.
3. Ha kész, a Finder megmutatja a visszaállított library-t. Meglévőt soha nem ír felül.

Ha csak kipróbálod a visszaállított library-t, megnyitás előtt kapcsold ki az **Automatikus mentés** pontot. Különben külön library-ként ezt is elmenti, minden médiájával együtt.

**Telepítés után egyszer próbáld ki a visszaállítást.** Egy mentés akkor biztos, ha már vissza is állítottad.

CommandPost nélkül, Terminalból:

```bash
bash plugin/fcp-backup/backup.sh restore "/út/a/mentéshez.tar.gz" "$HOME/Downloads"
```

## Amit nem ment

- Renderfájlok, proxyk és optimized videók. Ezeket a Final Cut Pro újra elő tudja állítani. Addig a visszaállított library-n sárga figyelmeztető ikon jelenhet meg.
- Pluginek, fontok és Motion template-ek.
- Olyan média, ami a library-n kívüli tárhelyen van, és a library nem hivatkozik rá.

A library-ből törölt média a mentésben megmarad, hogy a régebbi változatok is visszaállíthatók legyenek. Ha kell a hely, kézzel törölheted.

A napló helye: `~/Library/Logs/fcp-backup.log`. A működés részletei az [angol leírásban](README.md#how-it-works) vannak.

## Licenc

[MIT](LICENSE). Garancia nélkül: ami fontos, arról legyen második mentésed is. Nem áll kapcsolatban az Apple-lel vagy a CommandPosttal.
