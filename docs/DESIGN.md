# پل (Pol) — طراحی و پروتکل

گوشیِ دوم (آیفون یا اندروید) ⇄ گوشیِ اصلیِ دارای سیم‌کارت («میزبان»). بدونِ سرور؛ همهٔ ترافیک end-to-end رمز.
پکیج اندروید `com.raha.pol`، آیفون `ir.rahadata.pol` (قرارداد؛ با Sibapp باید هم‌نام شود).

## ۱. اجزا
- **Host (اندروید):** سرویسِ پیش‌زمینه (FGS نوع connectedDevice|phoneCall|microphone)، پس از بوت بالا می‌آید.
  فرایندها: LinkServer (BLE GATT+L2CAP و TCP)، CallBridge (InCallService)، SmsBridge، AudioBridge، ContactsBridge.
- **Client (iOS):** CoreBluetooth (central، حالتِ پس‌زمینه + state restoration) + Network.framework (TCP روی هات‌اسپات)،
  CallKit برای زنگ/صفحهٔ قفل، AVAudioEngine برای صدا. بدونِ PushKit/APNs.
- **Client-sim (لینوکس/پایتون):** همان پروتکل روی TCP (و BLE با bleak) برای تستِ بدونِ آیفون: `tools/pol_sim.py`.

## ۲. لایهٔ انتقال (Link)
جریانِ بایتیِ مطمئن و مرتب؛ هر پیام یک «فریم». سه انتقال، یک رابطِ واحد:
1. **TCP** روی هات‌اسپاتِ اندروید (یا هر Wi-Fi مشترک): host روی `0.0.0.0:47777` گوش می‌دهد؛ آیفون به gateway (معمولاً `192.168.43.1`/`172.20.10.1`/…)
   وصل می‌شود؛ شناساییِ دوطرفه با mDNS/Bonjour `_pol._tcp` + آخرین IPِ ذخیره‌شده. بیشترین پهنای باند → صدای بهتر.
2. **BLE L2CAP CoC:** host `listenUsingL2capChannel()` (API 29+)؛ PSM در characteristicِ `PSM` منتشر می‌شود. آیفون `openL2CAPChannel(psm)`.
   جریانِ بایتی با ~۱۰۰–۲۰۰ kbps واقعی → کدکِ کم‌نرخ.
3. **BLE GATT** (فقط سیگنال/بیدارباش و پشتیبان): سرویسِ `A0F1…` با characteristicهای `CTRL_WRITE`(write w/o response) و `CTRL_NOTIFY`(notify)
   — همان فریم‌های رمز‌شده در تکه‌های MTU. اعلانِ notify همان چیزی است که اپِ آیفونِ suspended را در پس‌زمینه بیدار می‌کند
   (CoreBluetooth `bluetooth-central` + `bluetooth-peripheral` نیاز نیست). پس از بیدار شدن، آیفون L2CAP/TCP را باز می‌کند.
- UUID سرویس: `6F1B0001-7A3C-4E0B-9C5D-0A9B0C0D0E01` ؛ CTRL_WRITE `…0002`، CTRL_NOTIFY `…0003`، PSM `…0004`، INFO `…0005`(خواندنی: نسخه + 4 بایتِ hash از hostId برای تشخیصِ میزبانِ جفت‌شده).
- Advertising: UUID سرویس + نام کوتاه؛ همیشه‌روشن (low-latency وقتی تماسی هست، balanced در حالتِ عادی).

## ۳. جفت‌شدن (QR)
QR (متنِ `pol://pair?d=<base64url(JSON)>`):
```
{"v":1,"id":"<hostId hex16>","pk":"<host static P-256 pub x963 b64>","t":"<token 16B b64>","n":"POCO F5","p":47777}
```
یک‌بارمصرف، اعتبار ۵ دقیقه، روی صفحهٔ میزبان. کلیدِ ثابتِ میزبان در Android Keystore (EC P-256).

## ۴. رمزنگاری (Noise-XK شخصی‌سازی‌شده — `Noise_XK_P256_AESGCM_SHA256`)
الگوی XK: کلاینت از قبل `s` میزبان را دارد (QR)؛ پیش‌گفتار (prologue) در جفت‌شدن = `"pol/1" || token`، در اتصالِ مجدد = `"pol/1"`.
```
<- s   (از QR)
-> e, es
<- e, ee
-> s, se          (کلیدِ ثابتِ کلاینت رمز‌شده؛ میزبان در حالتِ جفت‌شدن token را از prologue می‌پذیرد و کلیدِ کلاینت را ذخیره می‌کند؛
                   در اتصالِ مجدد فقط کلیدهای ذخیره‌شده پذیرفته می‌شوند)
```
- DH = ECDH P-256 (۳۲ بایتِ x)؛ H = SHA-256؛ KDF = HKDF-SHA256 (Noise)؛ AEAD = AES-256-GCM، nonce = 4 بایتِ صفر + counterِ ۶۴بیتی big-endian.
- پس از handshake دو CipherState: c2s و s2c. هر فریمِ دیتا: `len(u16 BE) || ctr(u64 BE صریح) || AEAD(plaintext)`؛ plaintext ≤ ۶۵۰۰ بایت.
  counter **صریح در فریم** است (نه ضمنی) تا یک نشست بتواند هم‌زمان از چند انتقال (BLE/TCP/اینترنت) عبور کند و فریم‌ها بی‌ترتیب برسند؛
  گیرنده با پنجرهٔ لغزندهٔ ۱۰۲۴تایی ریپلی را رد می‌کند. rekey هر 2^20 پیام. handshake روی BLE/TCP یکسان است (پیام‌های ۱–۳ با همان فریم‌بندیِ `len||bytes`).
- Replay/انسدادِ جفت‌شدن: ۵ تلاشِ ناموفق → QR باطل.

## ۵. پیام‌ها (plaintext)
بایتِ اول = نوع. نوع `0x01` = JSON کنترلی (UTF-8، `{"t":"…",…}`)، `0x02` = فریمِ صدا (باینری)، `0x03` = بلوکِ بزرگ (نسخهٔ بعد: همگام‌سازی مخاطبین).
```
audio: 0x02 | callId u16 | seq u16 | ts u32 (در واحدِ ۱/۱۶۰۰۰ ثانیه) | codec u8 (1=opus16k, 2=pcm16/16k, 3=g711u/8k) | payload
```
JSONهای کنترلی (جهت H→C میزبان به کلاینت، C→H برعکس):
| t | جهت | فیلدها |
|---|---|---|
| `hello` | هر دو | `v, name, caps[]` (caps: calls, sms, audio-opus, hotspot) |
| `state` | H→C | `batt, charging, sig(0-4), op, sims:[{slot,label,number?}]` |
| `call.in` | H→C | `id, number, name?, sim` |
| `call.state` | H→C | `id, s` (`ringing|dialing|active|held|ended`)، `reason?` |
| `call.accept` / `call.reject` / `call.end` / `call.hold` | C→H | `id` |
| `call.dial` | C→H | `number, sim?` → پاسخ `call.state` با id جدید |
| `call.dtmf` | C→H | `id, d` |
| `audio.start` | H→C | `id, codec, mode` (`direct|speaker|none`) — آغازِ جریانِ صدا |
| `audio.stop` | H→C | `id` |
| `sms.in` | H→C | `id, from, body, ts, sim, otp?` (otp = کدِ شش‌رقمی/چهاررقمیِ تشخیص‌داده‌شده) |
| `sms.send` | C→H | `rid, to, body, sim?` → `sms.sent{rid, ok, err?}` |
| `sms.sync` | C→H | `since` (ms) → H→C دسته‌هایی `sms.batch{items[], more}` |
| `contacts.sync` | C→H | `since?` → `contacts.batch` |
| `hotspot.info` | H→C | `ssid, pass?, on` |
| `ping`/`pong` | هر دو | `ts` |
جریانِ بیدارباش: میزبان وقتی `call.in` دارد و فقط لینکِ GATT برقرار است، همان فریم را روی CTRL_NOTIFY می‌فرستد (تکه‌تکه)؛ آیفون
بیدار می‌شود، فوراً `reportNewIncomingCall` (CallKit) می‌زند و همزمان L2CAP/TCP را برای صدا باز می‌کند.

## ۶. صدا
- فرمت: ۱۶ کیلوهرتز، mono، فریم ۲۰ms (۳۲۰ نمونه). کدکِ ترجیحی Opus ‏(VOIP، ۲۴ kbps، FEC)؛ پشتیبان PCM16 روی TCP و G.711u (۸k) روی BLE.
- jitter buffer ۶۰–۱۲۰ms سمتِ گیرنده؛ PLC با Opus.
- **جهتِ دانلینک (طرفِ مقابل → آیفون):** گرفتنِ صدای تماس روی اندروید. مسیرها به ترتیبِ اولویت (هر کدام در `docs/CALL-AUDIO-RESULTS.md` سنجیده می‌شود):
  1. `VOICE_DOWNLINK`/`VOICE_CALL` با سطحِ دسترسیِ shell (`Pol-Helper` از راهِ adb/Wireless-debugging، شبیهِ Shizuku) — کیفیتِ کامل.
  2. نقشِ dialer پیش‌فرض (InCallService) + `VOICE_COMMUNICATION`/`MIC` در حالتِ speaker.
  3. AccessibilityService-فعال + `VOICE_RECOGNITION`.
  4. بلندگو + میکروفون با AEC خاموش (راهِ آکوستیک، روی همهٔ دستگاه‌ها).
- **جهتِ آپلینک (آیفون → طرفِ مقابل):** تزریقِ صدا به تماس: (الف) مسیرِ HAL با helper (`incall music`/AudioTrack با usage/flag تلفن)،
  (ب) نقشِ dialer + AudioTrack در حالتِ `MODE_IN_COMMUNICATION` روی بلندگو و برداشت توسطِ میکروفونِ خودِ تماس (آکوستیک)،
  (ج) مسیرِ Bluetooth-SCO/HFP اگر میزبان در نقشِ AG به یک دستگاهِ مجازی وصل شود.
  انتخابِ مسیر خودکار است (probe در اولین تماس، ذخیره به‌ازای هر مدلِ گوشی).

## ۷. هات‌اسپات/اینترنت
میزبان `hotspot.info` می‌فرستد (SSID/رمز با `LocalOnlyHotspot` یا راهنمای دستی)؛ آیفون راهنمای اتصال نشان می‌دهد (iOS اجازهٔ
اتصالِ خودکار با `NEHotspotConfiguration` را می‌دهد — ساختِ QRِ Wi-Fi هم هست). وقتی آیفون روی هات‌اسپات است TCP فعال و اینترنت هم می‌آید.

## ۸. UI
فارسی، RTL، تمِ روشنِ فقط‌روشن. اندروید: Compose + Material3 + فونتِ ایران‌سنس/وزیر. iOS: SwiftUI، `layoutDirection = .rightToLeft`.
اشتراک: رها پی (بعد از کارکرد؛ ورودیِ `device-id` از Keychain/ANDROID_ID).

## ۹. ایمنی/ممنوعیت
- هیچ داده‌ای از شبکه عبور نمی‌کند؛ فقط لینکِ محلی. کلیدها در Keystore/Keychain.
- مجوزهای حساس (SMS، تماس، دسترسی‌پذیری) برای بازارهای ایرانی ممکن است رد شود؛ توزیع: سایت/رها استور.
- پیش از انتشارِ عمومی: بازبینیِ متن‌های فروشگاه و سایت.

## ۱۰. مسیرِ اینترنت (شهرِ دیگر) — خواستِ کارفرما ۱۴۰۵/۰۹/۲۸
هدف: آیفون و میزبان در دو شهر هم تماس (صدای دوطرفه) و پیامک رد و بدل کنند. نشستِ Noise از انتقال جداست (فریم‌های ctr-صریح)،
پس فقط «اتصال» عوض می‌شود، نه نشست.
### ۱۰.۱ ساختار
- **LinkManager** (هر دو سو): چند انتقال هم‌زمان نگه می‌دارد، رتبه: `L2CAP/TCP-محلی` > `P2P-UDP` > `رلهٔ اینترنت` > `GATT`. فریمِ جدید روی بهترینِ سالم
  می‌رود؛ فریمِ صدا اگر مسیرِ برتر افتاد، بی‌وقفه روی بعدی (جابه‌جایی وسطِ تماس؛ پنجرهٔ jitter ۱۲۰ms کفایت می‌کند). مسیرها هر ۲ ثانیه ping/rtt می‌سنجند.
  وقتی مسیرِ محلی برگشت، ترافیک به آن برمی‌گردد (hysteresis ۳ ثانیه).
- **رله `pol-relay` روی newapp** (کاربر و sandbox ِ جدا + `fixown`): WebSocket روی `wss://pol.rahadata.ir/r` (nginx → 127.0.0.1:47780؛ پیش از دست‌زدن `nginx -t` و فقط `reload`).
  اتاق = `relayId = HKDF(h_handshake, "pol/relay")` (۱۶ بایت؛ جدا از QR). سرور فقط `relayId` و بسته‌های AEADِ مات را جابه‌جا می‌کند؛ هیچ کلیدی ندارد.
  احرازِ ورود: هر سو `HMAC(relayKey, nonce سرور)` می‌فرستد (`relayKey` هم از handshake) — جلوگیریِ سوءاستفاده/DoS. سقفِ نرخ و اندازه، بدونِ لاگِ محتوا.
- **P2P (ICE-lite):** هر دو سو STUN با coturn روی newapp (`stun:newapp:3478`)، کاندیدها از راهِ رله (رمز‌شده) رد و بدل می‌شوند،
  UDP hole-punch؛ اگر نشد TURN (coturn، اعتبارِ موقتِ HMAC که رله صادر می‌کند) و در نهایت همان رلهٔ WebSocket. صدا روی UDP با همان فریم‌های AEAD.
  LiveKit لازم نیست (SFU نیاز نداریم و E2E خودمان را داریم)؛ coturn کافی است.
- پیامک/کنترل روی رله همیشه کار می‌کند؛ صدا با Opus ‏۲۴kbps (≈۳۰ kbps با سربار) روی همه مسیرها جا می‌شود.
### ۱۰.۲ بیدار کردنِ آیفون برای تماسِ ورودی (اپ در پس‌زمینه، بلوتوثِ میزبان در دسترس نیست)
گزینه‌ها و ارزیابی (نتیجهٔ عملی روی دستگاه در `docs/IOS-WAKE-RESULTS.md` ثبت می‌شود):
1. **PushKit/VoIP + APNs** — تنها راهِ رسمی و تمیز؛ اما نیازمندِ کلیدِ APNs و entitlementِ `aps-environment` به‌نامِ team ِ امضاکننده است.
   سیب‌اپ/سیبچه/اناردونی اپ را با گواهیِ خودشان دوباره امضا می‌کنند؛ ما کلیدِ APNs ِ آن team را نداریم → مگر خودِ استور سرویسِ پوش بدهد
   (باید از پشتیبانی‌شان پرسیده و روی آیفون سنجیده شود: آیا IPA امضاشده `aps-environment` دارد؟ `codesign -d --entitlements`). **سنجش با آیفون (فردا).**
2. **اتصالِ پایدار + حالتِ پس‌زمینهٔ دائمی (بدونِ APNs)** — راهی که بدونِ Apple Developer کار می‌کند و برای توزیعِ خارج از App Store مجاز است:
   WebSocket/NWConnection به رله + یکی از نگه‌دارنده‌ها: (الف) `UIBackgroundModes: audio` با حلقهٔ بی‌صدا (AVAudioSession `.playback` + mixWithOthers)،
   (ب) `location` با `allowsBackgroundLocationUpdates` و دقتِ کم (`kCLLocationAccuracyThreeKilometers`) — کم‌مصرف‌تر، (ج) `bluetooth-central` (برای حالتِ نزدیک).
   iOS اپ را تا زمانی که یکی از این‌ها فعال است زنده نگه می‌دارد؛ تماسِ ورودی از راهِ سوکتِ زنده می‌رسد → `reportNewIncomingCall`. هزینه: مصرفِ باتری ≈ ۲–۴٪/ساعت (باید سنجیده شود).
   نقطه ضعف: اگر کاربر اپ را force-quit کند یا iOS تحتِ فشارِ حافظه بکشد، تا بازشدنِ دستیِ اپ ساکت می‌ماند — ‹ری‌استارتِ مخفی› با `significant-location-change` (بیدارکنندهٔ ثبت‌شده در سیستم حتی پس از kill) پوشش می‌دهد.
3. **Web Push (PWA همراه)** — Safari/iOS 16.4+: Pushِ استانداردِ W3C از APNsِ خودِ Apple بدونِ حسابِ توسعه‌دهنده؛ اعلانِ بصری (نه زنگِ CallKit) → با زدن، اپ باز می‌شود
   و اتصال برقرار. پشتیبانِ اضطراری؛ سرورِ رله می‌تواند VAPID بفرستد (فقط یک اعلانِ «تماس از X»).
4. **Notification Service Extension** — فقط با Pushِ alert از APNs فعال می‌شود → همان محدودیتِ گزینهٔ ۱ (نیازِ entitlement)؛ بدونِ آن فایده‌ای ندارد.
5. **سرویسِ پوشِ استورها** — سؤال از Sibapp/Sibche/Anardoni (احتمالاً ندارند)؛ فقط در صورتِ وجود.
**تصمیمِ طراحی:** به‌طورِ پیش‌فرض (۲) + (۳) پیاده می‌شود و (۱) در صورتِ وجودِ entitlement فعال می‌شود؛ هر سه از یک رلهٔ واحد تغذیه می‌شوند
(رله هنگامِ `call.in` اگر آیفون سوکتِ زنده ندارد، VoIP/WebPush را برمی‌انگیزد).
### ۱۰.۳ ترتیبِ ساخت
نمونهٔ صدای تماس (امروز) → رلهٔ اینترنت (WS) + کلاینتِ شبیه‌ساز → اتصالِ کاندید/STUN → iOS keep-alive → Web Push.

## ۱۱. جزئیاتِ بایتیِ دقیق (مرجع: `tools/pol_proto.py` + `docs/PROTOCOL-VECTORS.json`)
- پروتکل: `Noise_XK_P256_AESGCM_SHA256` (نامِ ۲۷بایتی با صفر تا ۳۲ بایت پر می‌شود؛ h=ck=آن).
- کلید عمومی = x9.63 بدون فشرده‌سازی (۶۵ بایت، 0x04‖X‖Y). DH = ECDH-P256، خروجی ۳۲ بایتِ X. نانس = ۴ بایت صفر ‖ counterِ ۶۴بیتی big-endian.
- HKDF = همان HKDFِ Noise با HMAC-SHA256 (temp=HMAC(ck,ikm)؛ o1=HMAC(temp,01)؛ o2=HMAC(temp,o1‖02)).
- پیش‌گفتار: جفت‌شدن = `"pol/1"‖token(16B)`؛ اتصالِ مجدد = `"pol/1"`. MixHash(prologue) سپس MixHash(کلیدِ ثابتِ پاسخ‌دهنده).
- پیام ۱: `e(65) ‖ AEAD(payload="")`، پیام ۲: `e(65) ‖ AEAD("")`، پیام ۳: `AEAD(s 65B) ‖ AEAD("")` (هر AEAD با AAD=h، ۱۶ بایت tag).
  هر پیام handshake روی لینک: `len(u16 BE) ‖ msg`. آغازگر = آیفون. پس از split: آغازگر با c1 می‌فرستد و با c2 می‌گیرد.
- فریمِ دیتا: `len(u16 BE) ‖ ctr(u64 BE) ‖ AEAD(pt)` با AAD خالی و نانسِ برگرفته از همان ctr.
- `pair_secret = HKDF(h_final, "pol/pair-secret")` (اولین خروجی؛ فقط در handshakeِ جفت‌شدن ساخته و در Keystore/Keychain ذخیره می‌شود).
  `relay_id = HMAC(pair_secret,"pol/relay-id")[:16]`، `relay_key = HMAC(pair_secret,"pol/relay-key")`.
  اولین اتصالِ جفت‌شدن روی رله (قبل از داشتنِ pair_secret): `pair_relay_id = HMAC(token,"pol/pair-relay")[:16]` و `relay_key` = `HMAC(token,"pol/pair-relay-key")`.
- رله: اتاق با `relay_id`؛ اولین ورودی `sha256(relay_key)` را به‌عنوان verifier ثبت می‌کند و بعدی‌ها باید `relay_key` را بدهند (TLS). رله رمزِ فریم‌ها را نمی‌بیند.

## ۱۲. توافقاتِ پیاده‌سازیِ اندروید (۱۴۰۵/۰۹/۲۸ — تست‌شده با شبیه‌ساز)
- **hello**: کلاینت بعد از handshake اولین فریم را `{"t":"hello","v":1,"name":"<نام>","codecs":[1,2]}` می‌فرستد (۱=Opus، ۲=PCM16). میزبان `{"t":"hello","v":1,"name":..,"caps":[..],"codecs":[1,2]}` برمی‌گرداند و کدکِ هر نشست را خودش انتخاب می‌کند (اگر کلاینت ۱ را اعلام کرده باشد Opus وگرنه PCM). ترتیبِ دریافت: `state` سپس `hello`.
- **PSM** (characteristic ‏..0004): ۲ بایت، **big-endian** (u16). **INFO** (..0005): `[version=1] ‖ ۴ بایتِ اول از SHA-256(host_pub)[0:8]`.
- **رله**: WebSocket به `wss://pol.rahadata.ir/r`؛ هر WS-binary-message = دقیقاً یک فریم (`len‖…`، حتی پیام‌های handshake)؛ اولین پیامِ متنی `{"room":hex(relay_id),"proof":hex(relay_key),"role":"client"}`؛
  پاسخ `{"t":"joined","peer":bool}`؛ اگر `peer=false` منتظرِ `{"t":"peer","up":true}` بمان و **آن‌گاه** handshake را شروع کن (میزبان با رفتنِ همتا handshakeِ تازه می‌پذیرد، پس هر بار که `peer up` رسید می‌توان دوباره handshake کرد).
- **صدا**: فریمِ `0x02|callId u16|seq u16|ts u32|codec u8|payload`؛ codec=2 → PCM16 little-endian ۱۶kHz mono ۶۴۰ بایت (۲۰ms)؛ codec=1 → یک بستهٔ Opus (VOIP، ۱۶kHz، mono، ۲۰ms). میزبان صدای تماسِ فعال را می‌فرستد؛ فریم‌های کلاینت (همان قالب) به آپلینک تزریق می‌شوند.
- **پیام‌های دسته‌ای** (`sms.batch`, `contacts.batch`) اکنون یک پیام‌اند (<۶۴KB)؛ نسخهٔ بعد: تکه‌تکه با `more`.
- **حفظ حریم خصوصی**: هیچ محتوای پیامک/مخاطب/صدا در لاگ یا روی سرور ذخیره نمی‌شود؛ رله فقط بایتِ مات می‌بیند.

## ۱۳. Pol-Helper (دستیارِ shell) — راه‌اندازی بدونِ کامپیوتر
- لازم است چون فقط uid=shell دسترسیِ `CAPTURE_AUDIO_OUTPUT`/`MODIFY_AUDIO_ROUTING` دارد (docs/CALL-AUDIO-RESULTS.md).
- **جفت‌شدنِ یک‌باره:** گزینه‌های توسعه‌دهنده ← «اشکال‌زدایی بی‌سیم» روشن ← «جفت‌کردن با کد». کاربر پورتِ جفت‌شدن و کدِ ۶رقمی را در اپ وارد می‌کند؛ اپ با `libadb-android` (SPAKE2/TLS) جفت می‌شود (روی 127.0.0.1 هم کار می‌کند).
- **اتصال:** `autoConnect` (کشفِ mDNS)، و اگر نشد با `WRITE_SECURE_SETTINGS` (که helper به خودش می‌دهد) `adb_wifi_enabled` را ۰→۱ می‌کند تا دوباره اعلام شود. پس از اولین اتصال `tcpip:5555` فعال می‌شود تا اتصال‌های بعدی روی `127.0.0.1:5555` بدونِ Wi-Fi و بدونِ پرسش باشد (تا ری‌استارتِ گوشی).
- **اجرا:** `CLASSPATH=<apk> toybox setsid nohup app_process /system/bin com.raha.pol.Helper bridge 47791 <token>` — فرایندِ مستقل از جلسهٔ adb. helper به `127.0.0.1:47791` (سرورِ AudioBridge در اپ) وصل می‌شود، با ری‌استارتِ اپ دوباره وصل می‌شود، و برای هر تماس یک `AudioRecord(VOICE_DOWNLINK)` و یک `AudioTrack` با preferred device = Telephony Tx می‌سازد.
- **نگهبان:** `Host.keepHelper()` هر ۲۰–۶۰۰ ثانیه اگر helper وصل نیست دوباره راهش می‌اندازد (پس از بوت هم، با BootReceiver).
- **امنیت:** token تصادفیِ نصب؛ سوکت فقط روی loopback؛ کلیدِ adb در prefs خصوصیِ اپ؛ ابزارهای آزمایش فقط در debug.

## ۱۴. بیدارباشِ آیفون — آنچه ساخته شد (۱۴۰۵/۰۹/۲۸)
1. **نگه‌دارندهٔ پس‌زمینه در iOS** (`KeepAliveService`: صدای بی‌صدا / مکانِ کم‌دقت / bluetooth-central) + اتصالِ زندهٔ رله؛ با رسیدنِ `call.in` همان لحظه CallKit. (باید روی آیفون سنجیده شود.)
2. **Web Push (fallback، اکنون روی سرور فعال):** `https://pol.rahadata.ir/wake/` یک PWA است؛ آیفون لینکِ `https://pol.rahadata.ir/wake/#room=<relay_id hex>&proof=<relay_key hex>` را در Safari باز می‌کند (اپِ پل دکمهٔ «اعلانِ پشتیبان» دارد که آن را می‌سازد)، «افزودن به صفحهٔ اصلی» و فعال‌سازیِ اعلان. میزبان هنگامِ `call.in` اگر آن آیفون نشستی ندارد `POST /wake/ring` می‌زند (فقط «تماسِ ورودی» — بدونِ شماره/نام). iOS 16.4+، اعلانِ بصری؛ با لمس اپ باز و وصل می‌شود.
3. **PushKit/VoIP** فقط اگر استورِ بازامضاکننده `aps-environment` را نگه دارد (سنجشِ آیفون، docs/IPHONE-TEST-PLAN.md §۶).

## ۱۵. کلاینتِ اندروید (اندروید به اندروید) — خواستِ کارفرما ۱۴۰۵/۰۹/۲۸
یک اپ (`com.raha.pol`) با انتخابِ نقش در اولین اجرا: **میزبان** (گوشیِ دارای سیم‌کارت) یا **کلاینت** (گوشیِ بدونِ سیم/ثبت‌نشده). پروتکل، Noise_XK، QR، رله و Opus دقیقاً همان iOS است.
- **انتقال‌ها (سمتِ کلاینت = آغازگر):** TCP (آدرس‌های QR `a:[ip…]`، آخرین IP، gatewayِ وای‌فای/هات‌اسپات، پیش‌فرض‌های هات‌اسپات)، BLE central (اسکنِ UUIDِ سرویس ← PSM ← L2CAP؛ پشتیبان GATT)، رلهٔ اینترنت (`wss://pol.rahadata.ir/r`، role=client؛ با هر `peer up` handshakeِ تازه). نشست‌ها هم‌زمان‌اند؛ `bestSession()` = tcp > l2cap > relay > gatt؛ رویدادها dedupe می‌شوند؛ صدا فقط روی بهترین مسیر.
- **تماس:** `PolConnectionService` (self-managed ConnectionService + `PhoneAccount` با `CAPABILITY_SELF_MANAGED`)؛ ورودی: `call.in` → `addNewIncomingCall` → `onShowIncomingCallUi` → اعلانِ تمام‌صفحه (`ClientCallActivity`) با دکمه‌های پاسخ/رد؛ خروجی: `placeCall` ← `call.dial`؛ قطع/DTMF/بی‌صدا/بلندگو. اگر Telecom شکست خورد، اعلانِ تمام‌صفحهٔ مستقیم. مسیریابیِ صدا (هدست/بلوتوث) را سیستم انجام می‌دهد.
- **صدا:** `AudioRecord(VOICE_COMMUNICATION)` + AEC/NS/AGC → Opus ۱۶kHz/۲۰ms → لینک؛ لینک → `JitterBuffer` تطبیقی (هدف = clamp(60+4×jitter، 60..500)ms؛ PLC با Opus) → `AudioTrack(USAGE_VOICE_COMMUNICATION)`.
- **پیامک:** فهرست/گفتگو/ارسال، اعلانِ `MessagingStyle` با پاسخ از اعلان (RemoteInput) و «کپیِ کد» (OTP)؛ ذخیرهٔ محلیِ ۶۰۰ پیام. **مخاطبین:** `contacts.sync` ← نام‌گذاریِ تماس/پیامک. **تشخیص:** RTT، آمارِ jitter/PLC، مسیر.
- **پس‌زمینه بدونِ FCM:** `ClientService` (FGS نوعِ connectedDevice) با اتصالِ همیشه‌زنده (رله + TCP + BLE)، `ClientBootReceiver`، معافیت از باتری؛ بیدارباش = همان اتصالِ زنده (Doze با معافیتِ باتری)؛ UnifiedPush/Web Push فقط در صورتِ نیاز (فعلاً لازم نشده).
- **تست:** شبیه‌سازِ میزبان `tools/pol_host_sim.py` (TCP + رله، فرمان‌ها: call.in، sms، hotspot…) + POCO در نقشِ کلاینت؛ emulatorِ onprem فعلاً خاموش.


## ۱۶. نتیجهٔ تستِ میدانیِ اندروید به اندروید (۱۴۰۵/۰۹/۲۸، ۲۰۲۶-۱۲-۱۹)
**موفق:** دو گوشیِ واقعی (POCO F5 = میزبان با سیم‌کارت؛ Xiaomi/HyperOS 24117RN76G = کلاینت روی LTE، شهرِ دیگر) از راهِ اینترنت/رلهٔ pol.rahadata.ir: جفت‌شدن با متنِ QR، تماسِ ورودی از گوشیِ سوم روی کلاینت پاسخ داده شد، **صدای دوطرفه و کیفیت تأییدِ کاربر**، تماسِ خروجی از کلاینت (شماره‌گیریِ POCO) و قطعِ تمیز. بدونِ FCM/APNs.
**باگ‌های یافت‌شده در میدان و رفع‌شده (نسخه‌های ۰٫۲٫۱–۰٫۲٫۵):**
- کرشِ اولین اجرا: `lateinit` (Host.store / ClientCore.store) پیش از `start()` در اولین composition.
- `startForeground(connectedDevice)` در Android 14+ بدونِ مجوزِ هم‌خوان (CHANGE_WIFI_STATE اعلام شد؛ try/catch).
- پس از جفت‌شدن کلاینت روی وب‌سوکتِ «اتاقِ توکن» می‌ماند (میزبان آن اتاق را می‌بندد) و هرگز به اتاقِ `pair_secret` نمی‌رفت → اکنون اتاق را بازبینی و عوض می‌کند.
- DNS/VPN: اگر VPNِ گوشی بمیرد، اپ فرایند را به شبکهٔ زیرین (Wi-Fi/موبایل) می‌بندد (`NetBind`) و DNS رله به IPِ ثابت برمی‌گردد (`RelayDns`).
- توکنِ جفت‌شدن اکنون در prefs ماندگار است (۶۰ دقیقه) و بعد از جفت‌شدن اتاقِ رله فوراً ساخته می‌شود.
- کلاینت: زنگِ تماسِ ورودی (ConnectionService self-managed باید خودش بنوازد) ← `ClientRinger` (Ringtone + لرزش، رعایتِ سکوت/لرزش).
- آدرسِ رلهٔ خالی/نامعتبر باعثِ کرشِ `RelayHost` می‌شد (گزارشِ خودکارِ کرش به رله از یک OnePlus 8 Pro/Android 11) ← پیش‌فرض‌گذاری.
- ابزارِ عیب‌یابی: گزارشِ کرشِ بدونِ داده‌ی شخصی به `https://pol.rahadata.ir/crash` (فایلِ /var/lib/pol-relay/crash.log).
**باز:** reconnect هنگامِ تغییرِ شبکه در کلاینت (کدش هست، تازه منتشر شد)، بازگشتِ سرویس پس از kill شدنِ MIUI، Web Push/PWA روی اندروید، BLE واقعی، صدای کلاینت در حالتِ بلندگو/هدست.
