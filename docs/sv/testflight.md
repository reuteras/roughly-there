---
title: TestFlight
---

# Dela den genom TestFlight

TestFlight är Apples app för att prova appar som inte finns i App Store. Se först till att appen körs i
[din egen telefon](build.md), med fungerande [notiser](server.md).

## Ladda upp

1. I [App Store Connect](https://appstoreconnect.apple.com) väljer du **Apps > + > New App**. Välj iOS och ditt bundle ID. Namnet måste vara unikt i hela
   App Store. ”Roughly There” användes inte i App Store i USA, Storbritannien eller Sverige i december 2026, men bara det här steget visar om det är ledigt. SKU kan vara vad som helst.
2. I Xcode väljer du **Any iOS Device** högst upp, och sedan **Product > Archive**.
3. I fönstret som öppnas väljer du **Distribute App > App Store Connect** (eller **TestFlight Internal Only**) och **Upload**.
4. Vänta tills bygget syns under **TestFlight** i App Store Connect. Det kan ta en stund.
5. Svara på frågan om kryptering. Appen använder standardalgoritmer (X25519, HKDF, ChaCha20-Poly1305) mellan
   de två telefonerna, utöver HTTPS, allt genom Apples CryptoKit och URLSession: bara krypteringen i iOS, ingen egen.
   För det första bygget, i december 2026, var svaret **None of the algorithms mentioned above**. Det är du som intygar
   det, så läs Apples förklaring där. `ITSAppUsesNonExemptEncryption` är false i `ios/project.yml`, så senare
   uppladdningar frågar inte igen. Ändra det om appen får kryptering som inte är Apples.

För varje ny uppladdning höjer du `CURRENT_PROJECT_VERSION` i `ios/project.yml` och kör `xcodegen generate`.

## Bjud in

**Interna testare** passar ett par: ingen granskning behövs.

1. Bjud in din partner under **Users and Access**. Rollen Marketing räcker, begränsad till den här appen.
2. Skapa en intern grupp under **TestFlight** och lägg till er båda.
3. Båda installerar appen **TestFlight** på sin iPhone och tackar ja till inbjudan.

Byggen slutar fungera efter 90 dagar, så ladda upp ett nytt före dess.

**Externa testare** kan vara upp till 10 000, men Apple granskar appen först.

## I App Store Connect

Jämför dem med din egen version innan du använder dem. Lägg till svenska som språk i App Store Connect för de svenska
texterna. Valen som inte är texter står på [den engelska sidan](../testflight.md#app-information).

### Appinformation

- **Undertitel:** Var du är, på lika villkor
- **Integritetspolicyns adress:** [roughlythere.app/sv/privacy](https://roughlythere.app/sv/privacy).

### Appens integritet

Exakt plats (”precise location”), annat användarinnehåll (”other user content”, meddelandet för egen tid) och användar-id
(”user ID”). Alla är kopplade till användaren, för appens funktion. Spårning, i Apples mening av reklam eller
datamäklare: nej. Positioner och meddelanden är krypterade hela vägen mellan telefonerna, men det är försiktigast att ange
dem. `ios/App/PrivacyInfo.xcprivacy` anger samma sak.

### Information till testare

#### Beskrivning av betaversionen

> Roughly There låter två personer som är överens fråga var den andra är. Den som får en fråga får alltid veta det och
> bestämmer hur mycket som delas: en exakt position, ett ungefärligt område, namnet på en plats eller ingenting.

#### Vad som ska testas

> Koppla ihop två telefoner, lägg till en plats och fråga varandra. Prova egen tid, och en resväg om du pendlar.

### Till Apples granskare

Granskaren läser engelska, så texten är densamma för alla språk. Använd texten på
[den engelska sidan](../testflight.md#notes-for-the-reviewer).

### För App Store

Behövs inte för TestFlight.

- **Supportadress:** [roughlythere.app/sv/support](https://roughlythere.app/sv/support).
- **Tillgänglighet:** välj bort Kina (fastlandet). Appar där behöver ett kinesiskt ICP-registreringsnummer, och App Store
  Connect frågar efter fler formulär, som en säkerhetsbedömning.
- **Nyckelord:** `plats,dela,position,partner,par,var,hitta,integritet,samtycke,familj,vänner,pendla`

#### Reklamtext

> Fråga var din partner är – och hen får alltid veta att du frågade. Ni bestämmer var för sig hur mycket som visas: exakt,
> ett ungefärligt område, en plats eller inget.

#### Beskrivning

> Roughly There är till för två personer som vill veta ungefär var den andra är – på lika villkor.
>
> INGA TYSTA FRÅGOR
> När din partner frågar var du är får du veta det, och du ser exakt vad som visades.
>
> SAMMA REGLER ÅT BÅDA HÅLL
> Ni väljer var för sig hur många frågor per dag som får ställas. Det lägre antalet gäller för er båda.
>
> DIN EGEN NOGGRANNHET
> Dela en exakt position, ett område som är 100 m till 50 km brett, eller ingenting alls. Inne på en plats du har lagt
> till, som jobbet eller gymmet, visas bara namnet – aldrig var på platsen du är.
>
> EGEN TID
> Visa ett eget meddelande och en grövre position en stund.
>
> PÅ VÄG
> Lägg till din pendling, så svarar frågor ”På väg” även i tunnelbanan, där telefonen inte har någon position.
>
> INTEGRITET FRÅN BÖRJAN
> Positionerna krypteras mellan era två telefoner, så inte ens servern kan läsa dem. Ingen reklam, ingen spårning,
> inget konto med ditt namn.
>
> Roughly There är ingen larmtjänst: ett svar kan dröja, saknas eller vara fel.

## Be om omedelbar väckning

iOS väcker inte en app som har svepts bort. Apple har en särskild behörighet för platsdelning,
[Location Push Service Extension](https://developer.apple.com/documentation/corelocation/creating-a-location-push-service-extension).
Du måste ansöka om den hos Apple, och appen behöver mer arbete för att använda den. Det finns en text att utgå från på
[den engelska sidan](../testflight.md#ask-for-instant-wake-ups).
