---
title: Så fungerar det
---

# Så fungerar det

## Delarna

| Mapp      | Vad                                                                                           |
| --------- | --------------------------------------------------------------------------------------------- |
| `core/`   | Swift-paket: regler för vad som delas, resvägar, kryptering, API-klient                       |
| `ios/`    | SwiftUI-app                                                                                   |
| `server/` | JavaScript-server för Cloudflare Workers, som lagrar i en SQLite-databas i ett Durable Object |

## En fråga, steg för steg

Före den första frågan visar båda telefonerna en kod som görs av deras gemensamma nyckel, och den som skickade inbjudan godkänner den andra.

1. Servern räknar frågan och skickar en notis till partnerns telefon.
2. Om appen får svara automatiskt, och notiser är på, vaknar den, tillämpar ägarens regler och skickar ett krypterat svar.
3. En app som har svepts bort vaknar inte. Om platsåtkomst är **Alltid** startar Apple i stället ett litet tillägg till appen, som
   svarar enligt samma regler. Servern ber om det först när Apple har tagit emot notisen om frågan. Det första svaret gäller.
4. Efter 20 sekunder utan svar lämnar servern ut den _lagrade statusen_, om det finns en. Telefonen lämnar den där,
   krypterad, när en resväg eller egen tid börjar. Den lämnas bara ut vid en fråga, till den som frågade, och bara om Apple tog emot notisen.
5. Annars är frågan öppen i 15 minuter.

Om Apple inte tog emot notisen visar en öppen app en egen innan den svarar. Om det inte heller går väntar frågan på ett tryck.

Det första av de här som passar avgör svaret:

1. Egen tid: meddelandet, och ett område som aldrig är finare än vanligt
2. En plats: dess namn, och området som ägaren har ritat om noggrannheten inte är **Ingen position**. Aldrig positionen i det
3. En resväg: från, till, när ägaren gick och den senaste stationen
4. Ägarens noggrannhet

## En fråga om exakt position

Det är en egen sorts fråga, som bara en människa kan besvara. Den startar aldrig tillägget, och besvaras aldrig med en lagrad status.
Appen visar positionen på en karta och skickar just den, krypterad, när ägaren säger ja. Den är högst två minuter gammal.

Ett nej stannar i telefonen. Servern får inte veta det, så den som frågade kan inte skilja det från en telefon som ingen tittade på, och
frågan går ut efter 15 minuter. När ägaren har stängt av sådana frågor skickar servern ingen notis, men svarar den som frågade på samma sätt.
Frågan kan vara öppen samtidigt som en vanlig fråga, och båda räknas av från gränsen per dag.

## Vad servern kan se

| Den ser                                                | Den ser inte                           |
| ------------------------------------------------------ | -------------------------------------- |
| Vem som är ihopkopplad med vem                         | Positioner                             |
| När frågor ställdes och besvarades, och av vilken sort | Namn på platser, resvägar och personer |
| Gränser per dag, tidszon, notisadresser                | Meddelanden                            |
| Om frågor om exakt position är tillåtna                | Om du sa nej till en                   |

När en telefon lämnar en fråga öppen säger den till servern varför: den hade ingen position, eller så svarar ägaren för hand.
Den som frågade ser det i stället för bara ”Väntar på svar”. Det hör till frågan och tas bort med den efter 30 dagar.

Telefonerna kommer överens om en nyckel med X25519, blandad med en hemlighet i inbjudans länk. Servern får aldrig
hemligheten, så den kan inte utge sig för att vara din partner. Det får inte webbplatsen heller, eftersom webbläsare inte skickar den del av en
adress som står efter `#`. Alla normala svar är lika långa, så storleken avslöjar ingenting.

Servern bestämmer däremot _när_ saker händer. Den som driver den skulle kunna kasta frågor eller strunta i gränsen per dag.

## Varför det finns en server

Telefoner kan inte nå varandra direkt på ett pålitligt sätt. Servern skickar vidare frågor och svar, ber Apple skicka notiser, håller
reda på gränsen per dag och historiken, och förvarar den lagrade statusen tills någon frågar.

Den har ingen egen maskin. Cloudflare startar den när ett anrop kommer, och en liten databas rymmer allt.
`service.js` har reglerna och vet inget om Cloudflare, så den kan flyttas någon annanstans.

## Områden

En grov position är en kvadrat i ett fast rutnät. Varje fråga inom samma kvadrat ger samma svar, så
många frågor kan inte läggas ihop till en exakt position. En fråga strax före och en strax efter att en linje passeras avslöjar däremot linjen.

Kvadraten är aldrig mindre än vad telefonen vet. När positionen är osäker används i stället nästa nivå som är tillräckligt stor.

## Att avsluta, och att ändra sig

Den som slutar dela, raderar kontot eller stänger av automatiska svar åtlyds först av telefonen, även utan uppkoppling. Inställningarna
läses igen när positionen är hittad, precis innan ett svar skickas. Om ett val inte går att spara, till exempel när telefonen är full, tar appen
bort de äldre inställningarna och berättar det, eftersom tillägget inte svarar något utan dem. Servern får veta det så snart den går att nå. När en telefon säger att
ägaren svarar för hand raderar servern den lagrade statusen och använder den inte för den frågan. Telefonen numrerar
det den säger om sin status, så en äldre status som kommer fram sent avvisas.

## Kända begränsningar

- En telefon utan uppkoppling kan inte ta tillbaka en status som den redan har lämnat till servern. Den kan lämnas ut tills telefonen är uppkopplad igen, i högst 24 timmar.
- En app som har svepts bort kan bara svara om platsåtkomst är **Alltid**. iOS kan fördröja de andra, och begränsar hur ofta tillägget startas.
- iOS följer högst 20 områden per app. Bara resvägarnas ändar och stationer använder dem.
- Om egen tid börjar utan uppkoppling kan ett tidigare ”På väg” visas tills telefonen är uppkopplad.
- Servern skickar en notis för varje fråga, utom för frågor om exakt position som ägaren har stängt av. Den lämnar inte ut något av sig själv förrän Apple har tagit emot den. Det bevisar inte att
  telefonen visade den, eller att någon såg den. En telefon utan uppkoppling får den senare: Apple sparar den i upp till 30 dagar, men bara en
  för varje app, så efter flera frågor kanske bara den senaste. Historiken har alla, i 30 dagar eller tills någon av er slutar dela.
- Om någon stänger av notiser medan en status är lagrad
  kan den lämnas ut tills den går ut eller appen körs nästa gång.
- Om telefonen varken kan spara ett val bland inställningarna eller med nycklarna, och inte kan ta bort de äldre inställningarna, kan appen fortfarande svara enligt dem när den
  är stängd, tills servern vet att du har slutat dela. Appen varnar om det händer. Om du stänger av platsåtkomst för appen kan den inte dela någon ny position.
- Telefonen bestämmer vad den svarar. Den som ändrar appen kan skicka vad som helst. Orimliga värden visas inte.
- Den som har din upplåsta telefon kan ändra vad du delar.
- Den som avslutar raderar historiken för båda, även vem som frågade vem.
