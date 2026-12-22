# Prečica

Lična Mac aplikacija za jednog korisnika. Osnova je OpenShelf (MIT, vidi LICENSE i OPENSHELF-README.md).
Modul i izvršni fajl se i dalje zovu `OpenShelf`; aplikacija je `Precica.app`, ID `local.mihajlo.precica`.

## Stanje
Verzija 3.0.0: sve tri verzije iz plana su napisane, sklapaju se i prolaze testove. Ručna provera (dole) još nije urađena.

1. `make check` proverava tipove, `make test` pušta testove (radi i bez Xcode-a, preko `scripts/test.sh`).
2. `PRECICA_MATRIX=1 sh scripts/test.sh --filter PlanMatrixTests` proverava svaku konverziju iz plana na pravom fajlu. `PRECICA_IWORK=1` dodaje izvoz u Pages, Numbers i Keynote.
3. `PRECICA_RENDER=<folder> sh scripts/test.sh --filter NotchRenderTests` crta sve strane notcha u PNG.
4. `sh napravi.sh` pravi i otvara `build/Precica-<verzija>.pkg`.

## Novi delovi
- `Sources/OpenShelf/Notch/`: panel ispod notcha, kartice po tipu fajla, rezultat i vraćanje originala
- `Sources/OpenShelf/Clipboard/`: istorija kopiranja, šifrovanje, zabranjene aplikacije i reči
- `Tools/QRMaker.swift`, `Tools/PDF/PDFPageSize.swift`, `Settings/NotchSettingsPane.swift`, `App/FirstLaunch.swift`
- `Capture/`: snimak ekrana i premeštanje u Trash posle 24 sata (samo fajlovi iz evidencije)
- `Snippets/`: gotovi tekstovi (šifrovani istim ključem) i ćirilica/latinica
- `Windows/`: prelazak na prozor slovom, sličice, raspored; `Monitor/`: osvetljenje, zvuk, rezolucija
- Izbačeno: Sparkle ažuriranje

## Pravila koja se ne menjaju bez pitanja
- Tekst izveden iz kopiranog (čist tekst, drugo pismo) ide preko `ClipboardHistory.putDerivedText`, da ne uđe u istoriju.
- Istorija kopiranja nikad ne napušta Mac i na disku je samo šifrovana.
- Kad ne može da se utvrdi sa koje stranice je kopirano, stavka se ne pamti.
- Originali idu samo u Trash, nikad trajno brisanje, i tek kad rezultat postoji na disku.
- Rezultat nikad ne prepisuje original.

## Ručna provera posle sklapanja
⇧⌘Space bez selekcije, sa jednim PDF-om, sa više PDF-ova, sa slikom i videom. Prevlačenje fajla do notcha. ⇧⌘V pa Enter u pregledaču, Wordu i Claude Code-u. Kopiranje iz Ordina ne sme da se pojavi u istoriji. Podela PDF-a daje zasebne PDF-ove, bez ZIP-a. Obriši original, pa Vrati original.

⇧⌘2 snimak, pa Označi i Zamuti. ⌃⌥S gotov tekst u pregledaču. ⌥Tab i slovo prozora. Monitor: promena rezolucije se vraća posle 15 sekundi.
