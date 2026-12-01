# Staff Manager

Daily-wage attendance + salary app (Flutter + Supabase). Multi-user: har
account sirf apna data dekhta hai (RLS: owner_id = auth.uid()).

## Backend (pehle se live)

- Supabase project: `hajiri-pagar`
- URL: https://bsbmawulhfzuoiogfojx.supabase.co
- App me sirf **publishable (anon) key** use hota hai
  (`lib/supabase_config.dart`). Service_role key kabhi use mat karo.
- Tables (sab pe RLS ON): `profiles`, `app_settings`, `workers`,
  `attendance`, `advances`, `payments`.

## Features

1. **Login / Sign-up** — email + password (Supabase Auth), logout.
2. **Workers** — add / edit / deactivate / delete. Naam, daily rate
   (₹/shift), shift hours (default 8).
3. **Hajiri** — date chuno, har worker ke ghante 0.5-step se badhao.
   Overtime = shift se zyada ghante, same hourly rate.
   Pagar = ghante × (daily_rate ÷ shift_hours).
4. **Advance** — worker ko advance do (raqam + date), list + delete.
5. **Pagar / Clear & Reset** — payment karte time "Clear kis date tak"
   chuno. Us date tak ka hisaab CLEAR mark hota hai (date + time
   history me dikhta hai). Balance = clear ke BAAD ke kaam ki pagar −
   advance. Clear ki hui raqam kabhi dobara nahi judti.
6. **Dashboard** — har worker ka baki dena + mahine ka summary.
7. **Settings** — default shift hours, mahina kis date se shuru.
8. **Monthly Report** — har worker: kul ghante, overtime, gross,
   advance, payment, baki.

## Chalane ke liye

```bash
cd hajiri-pagar-app
flutter pub get
flutter run            # device/emulator/chrome
flutter build web      # release web build -> build/web/
```

## Notes

- UI Hinglish me hai (Hindi bolne wale shop owners ke liye).
- App display name: **Staff Manager**, package `com.ysprojects.hajiripagar`.
- Web build verify ho chuka hai (`flutter analyze` clean, `flutter build web` OK).
- APK build is baar nahi kiya gaya (task me mana tha) — Android ke liye
  GitHub Actions se build karna hoga (local Gradle VM pe nahi chalta).
