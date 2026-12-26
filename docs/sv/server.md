---
title: Kör servern
---

# Kör servern

Telefonerna hittar varandra genom en liten server. Den körs på [Cloudflare Workers](https://workers.cloudflare.com): du laddar upp
koden, och Cloudflare gör resten. Det finns ingen maskin att uppdatera, ingen domän att köpa och inget certifikat att förnya.

Gratisplanen tillåter [100 000 anrop per dag](https://developers.cloudflare.com/durable-objects/platform/pricing/). Två personer använder en bråkdel av det.

## Lägg upp den

Du behöver [Node](https://nodejs.org), som bara används för att ladda upp. På en Mac: `brew install node`.

1. Skapa ett gratis konto hos [Cloudflare](https://dash.cloudflare.com/sign-up).
2. Gå till mappen `server` i Terminal och kör:

```sh
npm ci
npx wrangler login      # öppnar webbläsaren
npm run deploy
```

Servern finns sedan på `https://api.roughlythere.app`, som
Cloudflare ordnar själv. Det kan ta några minuter första gången. Öppna
[api.roughlythere.app/health](https://api.roughlythere.app/health). Där ska det stå `{"ok":true,"push":false}`.

**Kör du en egen kopia?** Ändra `routes` i `server/wrangler.jsonc` till en domän i ditt Cloudflare-konto, eller ta bort
`routes` och sätt `workers_dev` till `true` för att bara använda gratisadressen, till exempel `https://roughlythere.dittnamn.workers.dev`.
Ta också bort `SECURITY_TXT`, eller ändra den till din egen `security.txt`, så att rapporter om din server når dig.

`ratelimits` stoppar en flod av anrop från ett och samma nät. Dess `namespace_id` kan vara vilket nummer som helst som inget annat i ditt
Cloudflare-konto använder.

Adressen är `ServerURL` när du [bygger appen](build.md).

## Slå på notiser

1. I ditt [Apple-utvecklarkonto](https://developer.apple.com/account/resources/authkeys/list), under **Keys**, lägger du till en nyckel med
   **Apple Push Notifications service (APNs)**. Om du får frågan, låt den fungera för både sandbox och production.
2. Ladda ner filen `.p8`. **Den kan bara laddas ner en gång.** Förvara den säkert, och lägg den aldrig i Git.
3. Spara fyra hemligheter hos Cloudflare från mappen `server`. Den första läser filen, och de andra ber dig klistra in ett värde:

```sh
npx wrangler secret put APNS_KEY < ~/Downloads/AuthKey_XXXXXXXXXX.p8
npx wrangler secret put APNS_KEY_ID
npx wrangler secret put APNS_TEAM_ID
npx wrangler secret put APNS_TOPIC
```

| Hemlighet      | Värde                                                |
| -------------- | ---------------------------------------------------- |
| `APNS_KEY_ID`  | Tio tecken, som syns bredvid nyckeln och i filnamnet |
| `APNS_TEAM_ID` | Ditt Team ID, under **Membership details**           |
| `APNS_TOPIC`   | Appens bundle ID, exakt som i `ios/project.yml`      |

### Se att det fungerar

Öppna din adress med `/push-check` på slutet. Den ber Apple skicka en notis till en telefon som inte finns, vilket visar om
Apple godtar din nyckel. Du behöver inte appen för det. Sidan stängs av sig själv när den första telefonen med notiser har anslutit,
och visar sedan `setup_done`.

| Svar                                   | Betydelse                                                                                                         |
| -------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| `ok` för båda                          | Notiser är klara                                                                                                  |
| `403 InvalidProviderToken`             | Nyckeln, nyckelns ID eller Team ID är fel                                                                         |
| `400 TopicDisallowed` eller `BadTopic` | Bundle ID är fel, eller så får nyckeln inte användas för det                                                      |
| `403 BadEnvironmentKeyInToken`         | Nyckeln fungerar bara för den ena. TestFlight använder production, och appar startade från Xcode använder sandbox |
| `could not reach Apple`                | Cloudflare kunde inte ansluta. Rapportera det gärna                                                               |

## Sköt om den

- **Uppdatera:** hämta den nya koden och kör sedan `npm ci && npm run deploy`. Uppgifterna finns kvar.
- **Se vad som händer:** `npm run logs` visar anrop när de kommer.
- **Ta bort allt:** `npx wrangler delete` tar bort servern och dess uppgifter.

Cloudflare kan återställa databasen till valfri tidpunkt under de senaste 30 dagarna, så raderad historik är inte borta därifrån förrän då.
Bara du, som äger kontot, kan göra det, och positionerna där är fortfarande krypterade.
