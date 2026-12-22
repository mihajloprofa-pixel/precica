# Prečica

Lična Mac aplikacija za jednog korisnika. Osnova je OpenShelf (MIT, vidi LICENSE i OPENSHELF-README.md).
Modul i izvršni fajl se i dalje zovu `OpenShelf`; aplikacija je `Precica.app`, ID `local.mihajlo.precica`.

## Stanje
Kod je napisan bez pristupa Mac kompajleru: provereni su samo sintaksa i logika. **Prvi zadatak je da se sklopi.**

1. `make check` i ispravi greške kompajlera (Swift 6, stroga konkurentnost). Ne menjaj ponašanje da bi greška nestala.
2. `swift test --filter "NotchCatalogTests|ClipboardTests|FinishTests"` (traži Xcode; bez njega preskoči i reci to korisniku). `pagesFitThePaper` posebno proverava da li `PDFPage.draw` sam primenjuje rotaciju i pomeraj.
3. `sh napravi.sh` pravi i otvara `build/Precica-<verzija>.pkg`.

## Novi delovi
- `Sources/OpenShelf/Notch/`: panel ispod notcha, kartice po tipu fajla, rezultat i vraćanje originala
- `Sources/OpenShelf/Clipboard/`: istorija kopiranja, šifrovanje, zabranjene aplikacije i reči
- `Tools/QRMaker.swift`, `Tools/PDF/PDFPageSize.swift`, `Settings/NotchSettingsPane.swift`, `App/FirstLaunch.swift`
- Izbačeno: Sparkle ažuriranje

## Pravila koja se ne menjaju bez pitanja
- Istorija kopiranja nikad ne napušta Mac i na disku je samo šifrovana.
- Kad ne može da se utvrdi sa koje stranice je kopirano, stavka se ne pamti.
- Originali idu samo u Trash, nikad trajno brisanje, i tek kad rezultat postoji na disku.
- Rezultat nikad ne prepisuje original.

## Ručna provera posle sklapanja
⇧⌘Space bez selekcije, sa jednim PDF-om, sa više PDF-ova, sa slikom i videom. Prevlačenje fajla do notcha. ⇧⌘V pa Enter u pregledaču, Wordu i Claude Code-u. Kopiranje iz Ordina ne sme da se pojavi u istoriji. Podela PDF-a daje zasebne PDF-ove, bez ZIP-a. Obriši original, pa Vrati original.
