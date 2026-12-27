---
title: Bygg den själv
---

# Bygg den själv

Den här guiden förutsätter att du aldrig har gjort en iPhone-app. Den tar dig från ingenting till att appen
körs på din Mac, och sedan i en telefon. Xcode och Apples utvecklarsidor är på engelska, så deras namn är inte översatta här.

## Vad du behöver

| För att              | Behöver du                                                                                             |
| -------------------- | ------------------------------------------------------------------------------------------------------ |
| Prova den på din Mac | En Mac som klarar en aktuell version av Xcode. Inget utvecklarkonto hos Apple                          |
| Köra den på iPhone   | Också ett medlemskap i [Apple Developer Program](https://developer.apple.com/programs/), 99 USD per år |

Ett gratis Apple-konto räcker inte för en telefon, eftersom det inte kan göra appar med pushnotiser.

Några ord som du möter:

- **Xcode**: Apples program för att göra appar.
- **Simulator**: en iPhone i ett fönster på din Mac.
- **Terminal**: ett program på din Mac där du skriver kommandon. Hitta det med Spotlight (⌘ mellanslag).
- **Bundle ID**: appens unika namn, till exempel `com.dittnamn.roughlythere`.
- **Signering**: så vet Apple vem som har gjort appen. Xcode sköter nästan allt.

## Del 1: På din Mac

### 1. Installera verktygen

1. Installera **Xcode** från Mac App Store. Det är stort, så räkna med att det tar tid.
2. Öppna Xcode en gång. Godkänn villkoren, och låt det installera plattformen **iOS** när det frågar.
3. Installera [Homebrew](https://brew.sh) genom att klistra in kommandot från dess förstasida i Terminal.
4. I Terminal:

```sh
brew install xcodegen node git
```

### 2. Hämta koden

På projektets sida på GitHub väljer du **Code > Download ZIP** och packar upp filen. Om du använder Git klonar du i stället.

Skriv `cd` och ett mellanslag i Terminal, dra den uppackade mappen till fönstret och tryck på retur.
Nu är du ”i” den mappen.

### 3. Starta servern

```sh
cd server
npm ci
npm start
```

Det ska stå `Ready on http://localhost:8080`. Det är samma server som hos Cloudflare, men den körs på din Mac, utan konto.
Låt fönstret vara öppet. Ctrl C stoppar den.

### 4. Öppna projektet

Öppna ett andra Terminal-fönster, gå till den uppackade mappen på samma sätt och kör:

```sh
cd ios
xcodegen generate
open RoughlyThere.xcodeproj
```

`xcodegen` gör Xcode-projektet av `project.yml`. **Ändra inställningar i `project.yml`, inte i
Xcode**, och kör `xcodegen generate` igen. Annars försvinner ändringarna nästa gång.

### 5. Peka appen mot din server

1. I Xcodes meny väljer du **Product > Scheme > Edit Scheme…**
2. Välj **Run** till vänster och fliken **Arguments**.
3. Kryssa i `ROUGHLYTHERE_SERVER` under **Environment Variables**.

Det påverkar bara appen när den startas från Xcode.

### 6. Kör den

1. Klicka på enhetens namn högst upp i fönstret och välj en iPhone-simulator.
2. Tryck på ▶. Första bygget tar några minuter.
3. Tryck på **Skapa inbjudan** när appen visas.

Simulatorn är på engelska från början. Byt språk i den under **Settings > General > Language & Region**.

### 7. Var båda personerna

Med [`just`](https://just.systems) installerat (`brew install just`) bygger ett enda kommando appen och startar den i två simulatorer, den andra på
svenska, med var sin position:

```sh
just phones http://127.0.0.1:8080
```

En ny simulator startas om en gång av sig själv, eftersom iOS annars inte ger den någon adress för notiser.

1. I den första trycker du på **Create invite** och **Send invite** och kopierar länken. I den andra klistrar du in den och trycker på **Anslut**.
2. Jämför koderna, och tryck på **Same code, approve** i den första.
3. Fråga den ena från den andra. En server utan nyckel för notiser kan inte skicka några, så låt appen vara öppen i den som får frågan. Den letar
   efter frågor var 15:e sekund.

`just a-home`, `just a-work` och `just a-travel` flyttar den första. `just wipe-phones` raderar båda, så att du kan börja om.

## Del 2: På en iPhone

### 1. Fyll i dina uppgifter

Gå först med i [Apple Developer Program](https://developer.apple.com/programs/enroll/). Det kan ta ett par dagar att bli godkänd.
Ändra sedan det här i `ios/project.yml`:

| Inställning             | Värde                                                                                                                                                                                            |
| ----------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `DEVELOPMENT_TEAM`      | Ditt Team ID, tio tecken, under **Membership details** i ditt [utvecklarkonto](https://developer.apple.com/account)                                                                              |
| `APP_BUNDLE_IDENTIFIER` | Ett eget, till exempel `com.dittnamn.roughlythere`. Bokstäver, siffror, punkter och bindestreck                                                                                                  |
| `SiteURL`               | Din egen kopia av webbplatsen, även i `associated-domains`, med din app i `docs/.well-known/apple-app-site-association`. Utan en egen låter du den vara: inbjudningar får då klistras in i appen |
| `ServerURL`             | Adressen till [din server](server.md), till exempel `https://roughlythere.dittnamn.workers.dev`                                                                                                  |

Servern på din Mac räcker inte för det här: telefoner behöver en som de alltid kan nå.

Kör `xcodegen generate` igen.

### 2. Logga in och anslut

1. Öppna **Xcode > Settings > Accounts** i Xcode och lägg till ditt Apple-konto.
2. Anslut din iPhone med kabel och tryck på **Lita på** i den.
3. På din iPhone slår du på **Inställningar > Integritet och säkerhet > Utvecklarläge**. Den startar om. Valet visas
   när telefonen har varit ansluten till Xcode.
4. Avmarkera `ROUGHLYTHERE_SERVER` igen i **Edit Scheme…**
5. Välj din iPhone högst upp och tryck på ▶.

Använd [TestFlight](testflight.md) för att lägga appen i din partners telefon utan kabel.

## Testa på två telefoner

Det här går inte att testa i en simulator. Prova det innan ni litar på appen.

- [ ] En fråga ger en notis i den andra telefonen
- [ ] Den besvaras när den andra telefonen är låst och appen är i bakgrunden (platsåtkomst **Alltid**)
- [ ] Den besvaras också när appen har svepts bort (platsåtkomst **Alltid**)
- [ ] Med platsåtkomst **När appen används** besvaras den _inte_, men **Dela nu** i notisen fungerar
- [ ] När notiser är avstängda för appen besvaras ingen fråga automatiskt
- [ ] På jobbet visas bara namnet, från flera ställen i byggnaden
- [ ] Egen tid visar meddelandet och ingen plats
- [ ] Efter att du har gått hemifrån på en resväg ger en fråga i flygplansläge ”Troligen på väg” efter ungefär 20 sekunder
- [ ] När en station passeras ändras det till ”På väg”
- [ ] Batteriet räcker som vanligt under en vanlig dag

## När något går fel

| Meddelande eller problem                                       | Prova                                                                                          |
| -------------------------------------------------------------- | ---------------------------------------------------------------------------------------------- |
| `command not found: brew`                                      | Följ ”Next steps” som Homebrew skrev ut när det installerades                                  |
| `Unsupported engine`, eller ett fel från `wrangler`            | `brew upgrade node`, och sedan `npm ci` igen                                                   |
| ”Signing requires a development team”                          | Fyll i `DEVELOPMENT_TEAM` och kör `xcodegen generate`                                          |
| ”Bundle identifier is not available”                           | Någon annan har det. Välj ett annat                                                            |
| ”Personal development teams do not support Push Notifications” | Det betalda medlemskapet är inte aktivt än, eller så är fel team ifyllt                        |
| Appen når inte servern                                         | Körs servern? Är `ROUGHLYTHERE_SERVER` ikryssad för simulatorn, och avmarkerad för en telefon? |
| Konstiga fel efter att koden har uppdaterats                   | **Product > Clean Build Folder**, och sedan ▶                                                  |

## Hitta i koden

- `ios/LocationPush` är tillägget som svarar när appen inte körs, och `ios/Shared` det som tillägget och appen har gemensamt.
- `ios/NotificationService` är tillägget som tar bort ljudet från notiser under egen tid.
- `ios/App/HomeView.swift` och de andra filerna `…View.swift` är skärmarna. Texterna där är på engelska.
- `ios/App/sv.lproj/Localizable.strings` har de svenska texterna, och `core/Sources/RoughlyThereCore/Resources/sv.lproj` svarens texter.
- `core/Sources/RoughlyThereCore/Answer.swift` avgör vad som delas. Läs den först.
- `cd core && swift test` testar de reglerna. Kör det efter en ändring.

Apples [handledningar i SwiftUI](https://developer.apple.com/tutorials/swiftui) är ett bra nästa steg.
