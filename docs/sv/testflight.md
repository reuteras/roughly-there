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

## Texter till testare och Apple

Jämför dem med din egen version innan du skickar dem. Lägg till svenska som språk i App Store Connect för de svenska texterna.

### Beskrivning av betaversionen

> Roughly There låter två personer som är överens fråga var den andra är. Den som får en fråga får alltid veta det och
> bestämmer hur mycket som delas: en exakt position, ett ungefärligt område, namnet på en plats eller ingenting.

### Vad som ska testas

> Koppla ihop två telefoner, lägg till en plats och fråga varandra. Prova egen tid, och en resväg om du pendlar.

### Till Apples granskare

Granskaren läser engelska. Använd texten på [den engelska sidan](../testflight.md#notes-for-the-reviewer).

**Integritetspolicyns adress:** [roughlythere.app/sv/privacy](https://roughlythere.app/sv/privacy).

**Svar om appens integritet:** exakt plats (”precise location”) och användar-id (”user ID”). Båda är kopplade till användaren, för appens funktion, inte för spårning.
Positionerna är krypterade hela vägen mellan telefonerna, men det är försiktigast att ange dem.

## Be om omedelbar väckning

iOS väcker inte en app som har svepts bort. Apple har en särskild behörighet för platsdelning,
[Location Push Service Extension](https://developer.apple.com/documentation/corelocation/creating-a-location-push-service-extension).
Du måste ansöka om den hos Apple, och appen behöver mer arbete för att använda den. Det finns en text att utgå från på
[den engelska sidan](../testflight.md#ask-for-instant-wake-ups).
