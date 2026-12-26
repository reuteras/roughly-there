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

Texterna, skärmbilderna och en del av inställningarna är filer i [`ios/fastlane`](https://github.com/reuteras/roughly-there/tree/main/ios/fastlane), på engelska och svenska, och
[fastlane](https://fastlane.tools) skickar dem till App Store Connect. Resten fyller du i för hand. De valen står på
[den engelska sidan](../testflight.md#app-information). Jämför allt med din egen version innan du använder det.

### Skicka texter och skärmbilder med fastlane

En gång, på din Mac:

1. Installera det: `brew install fastlane`.
2. I App Store Connect, under **Users and Access > Integrations > App Store Connect API**, skapar du en teamnyckel med
   rollen **App Manager**. Ladda ner den till `keys/` i den uppackade mappen. Den går bara att ladda ner en gång. Det är
   inte samma nyckel som för [notiser](server.md).
3. I den uppackade mappen gör du om nyckeln till den form som fastlane läser. Byt ut båda `KEYID` och `ISSUER` mot
   nyckelns ID och ”issuer ID” från samma sida:

```sh
jq -n --arg key_id KEYID --arg issuer_id ISSUER --rawfile key keys/AuthKey_KEYID.p8 '$ARGS.named' \
    > keys/app-store-connect.json
chmod 600 keys/*
```

Dela aldrig filerna och lägg aldrig in dem i Git. Git ignorerar `keys/`.

Om du kör en egen kopia ändrar du bundle ID i `Deliverfile` och `Fastfile`, och adresserna och texterna. De engelska
texterna är för **English (U.S.)**. Om din app har en annan engelska i App Store Connect byter du namn på mapparna `en-US`
och ändrar `en-US` i `Fastfile`, annars får appen båda.

Sedan, i `ios/`:

| Kommando                   | Vad det gör                                                                                                          |
| -------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `fastlane fetch`           | Skriver över `metadata/` med det som finns i App Store Connect nu. `git status` och `git diff` visar vad som skiljer |
| `fastlane metadata`        | Skickar `metadata/` till sidan i App Store, när du har godkänt en förhandsvisning. Lägger till svenska om det saknas |
| `fastlane screenshots`     | Ersätter skärmbilderna med dem i `screenshots/`, när du har godkänt en förhandsvisning                               |
| `fastlane testflight_info` | Skickar `testflight/` och texten till granskaren till TestFlight. Kräver ett uppladdat bygge                         |

Kör `fastlane fetch` först, så att du inte skriver över något som du har ändrat på webben. `git restore fastlane/metadata`
tar tillbaka filerna. En tom fil eller en fil som saknas ändrar ingenting i App Store Connect. Inget av kommandona laddar
upp ett bygge, bjuder in någon eller skickar något till granskning.

Med [just](https://just.systems) (`brew install just`) heter samma kommandon `just store-fetch`, `just store-metadata`, `just store-screenshots` och
`just store-testflight`, och fungerar från alla mappar. `just` visar alla kommandon.

Stegvis lansering (”phased release”) och nollställning av betygen väljs i `Deliverfile`, där båda är avstängda.
`fastlane metadata` tar bort dem från versionen om du har slagit på dem i App Store Connect.

### Appinformation

Namnet, undertiteln, kategorierna och integritetspolicyns adress skickas av `fastlane metadata`.

### Appens integritet

För hand, eftersom Apple inte låter en API-nyckel ändra det.

Exakt plats (”precise location”), annat användarinnehåll (”other user content”, meddelandet för egen tid) och användar-id
(”user ID”). Alla är kopplade till användaren, för appens funktion. Spårning, i Apples mening av reklam eller
datamäklare: nej. Positioner och meddelanden är krypterade hela vägen mellan telefonerna, men det är försiktigast att ange
dem. `ios/App/PrivacyInfo.xcprivacy` anger samma sak.

### Information till testare

Skickas av `fastlane testflight_info`: [beskrivningen och vad som ska testas](https://github.com/reuteras/roughly-there/tree/main/ios/fastlane/testflight/sv), e-postadressen för
synpunkter och webbplatsens adress. Ingen inloggning behövs.

### Till Apples granskare

Granskaren läser engelska, så [texten](https://github.com/reuteras/roughly-there/blob/main/ios/fastlane/metadata/review_information/notes.txt) är densamma för alla språk. Både `fastlane metadata` och
`fastlane testflight_info` skickar den. Apple kräver också en kontaktperson,
som testarna inte ser. Samma kommandon skickar även den, från filer som Git ignorerar. Skapa dem en gång, i `ios/`:

```sh
cd fastlane/metadata/review_information
echo "Förnamn" > first_name.txt
echo "Efternamn" > last_name.txt
echo "du@example.com" > email_address.txt
echo "+46701234567" > phone_number.txt
```

`fastlane fetch` skriver över även de här filerna, och tömmer dem om App Store-sidan saknar kontaktperson. Kör `fastlane metadata`
före nästa hämtning, eller spara en kopia.

Har du två Mac-datorer räcker det med filerna på den ena: App Store Connect sparar kontaktpersonen, och filer som saknas ändrar
ingenting. Så här får du filerna på båda:

1. Kopiera `keys/app-store-connect.json` till den andra datorn, med AirDrop eller en lösenordshanterare. Filen ger tillgång till
   ditt konto i App Store Connect.
2. Kör `fastlane metadata` på datorn som har filerna. Det skickar alla texter till App Store, efter att du godkänt en förhandsvisning.
3. Spara eventuella ändringar i `metadata/` i Git på den andra datorn och kör sedan `fastlane fetch`. Det läser App Store-sidan, inte
   TestFlight, så utan steg 2 blir filerna tomma.

### För App Store

Behövs inte för TestFlight.

- **Beskrivning, reklamtext, nyckelord, copyright och supportadress:** finns i [`metadata`](https://github.com/reuteras/roughly-there/tree/main/ios/fastlane/metadata) och skickas av
  `fastlane metadata`.
- **Skärmbilder:** finns i [`screenshots`](https://github.com/reuteras/roughly-there/tree/main/ios/fastlane/screenshots) och skickas av `fastlane screenshots`. `just screenshots` tar
  nya på en Mac, från en Pro Max-simulator. [Apple kräver](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) bilder från en stor iPhone, till exempel 1320 × 2868 pixlar, och
  förminskar dem för de andra. Bilder från en vanlig iPhone eller en Pro räcker inte. De får inte ha genomskinlighet.
- **Skärmbilder för iPhone Duo:** krävs från april 2027 för appar som är byggda med SDK:n för iOS 27.1 eller senare. `just screenshots` tar
  dem också, med Xcode 27.1 eller senare och en simulator för iPhone Duo: 2853 × 2007 pixlar från den inre skärmen och 1398 × 2034
  från den yttre. Apple skriver inte om det räcker med en av skärmarna, så det finns bilder från båda, högst tio tillsammans. Sidan i
  App Store visar då att appen är gjord för iPhone Duo.
- **Nyheter:** skriv dem i `release_notes.txt` på båda språken för varje version efter den första. Den första har inga.
- **Tillgänglighet:** välj bort Kina (fastlandet). Appar där behöver ett kinesiskt ICP-registreringsnummer, och App Store
  Connect frågar efter fler formulär, som en säkerhetsbedömning.

## Omedelbar väckning

iOS väcker inte en app som har svepts bort. Apple har en särskild funktion för platsdelning,
[Location Push Service Extension](https://developer.apple.com/documentation/corelocation/creating-a-location-push-service-extension).
Den finns bland funktionerna för appens App ID i utvecklarkontot. Appen har ett sådant tillägg, `ios/LocationPush`, med ett eget
App ID. De två delar en mapp, en appgrupp. Med automatisk signering lägger Xcode till allt det här i kontot.
