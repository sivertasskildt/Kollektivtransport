# Personvernerklæring for AktivOvergang

Sist oppdatert: 27. desember 2026

AktivOvergang er en norsk kollektivreiseplanlegger som hjelper deg med å gå deler av ruten i stedet for å vente på stoppestedet.

## Hvilke data som brukes

- **Presis posisjon:** Appen bruker enhetens posisjon (kun mens appen er i bruk) for å finne nærliggende avganger, beregne gangruter og finne hvilket stopp langs ruten du rekker å gå til. Koordinatene sendes kun for å utføre selve ruteberegningen til:
  - **Entur Journey Planner API** (kollektivdata for Norge)
  - **Apple MapKit** (adressesøk og gangveier)
- **Ingen identitetsdata:** Posisjonsdata knyttes ikke til deg som person og lagres ikke av utvikleren.

## Lokal lagring på enheten

Følgende lagres kun lokalt på din egen iPhone via `UserDefaults`:

- Valgt ganghastighet
- Valgt sikkerhetsmargin
- Hvorvidt introduksjonen er fullført
- Dine lagrede favorittsteder

Disse dataene sendes ikke til noen server drevet av utvikleren og forsvinner hvis du sletter appen.

## Sporing, analyse og konto

- Ingen brukerkonto eller innlogging
- Ingen reklame
- Ingen sporing på tvers av apper eller nettsteder
- Ingen tredjeparts analyseverktøy

## Datakilder

Rutedata leveres av [Entur](https://developer.entur.org/) under Norsk lisens for offentlige data (NLOD 2.0).

## Kontakt

Har du spørsmål om personvern, ta kontakt via [GitHub Issues](https://github.com/sivertasskildt/Kollektivtransport/issues).

---

## English Summary

**AktivOvergang** uses your precise location only while the app is in use to fetch nearby public transit departures (via the Norwegian [Entur](https://developer.entur.org/) API, NLOD 2.0) and calculate walking routes and place search results (via Apple MapKit). Location data is not linked to your identity and is not stored by the developer. Settings (walking speed, safety margin, onboarding state) and saved favorite locations are stored strictly locally on your device using `UserDefaults`. The app has no accounts, no ads, no tracking, and no third-party analytics. For support or privacy inquiries, please open an issue at [github.com/sivertasskildt/Kollektivtransport/issues](https://github.com/sivertasskildt/Kollektivtransport/issues).
