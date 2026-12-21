# وضعیت پروژهٔ «پل» (iOS) — ir.rahadata.pol

## ساختار
- `Sources/Core` — منطقِ خالص (بدون UI)، با XCTest پوشش داده می‌شود: `NoiseCrypto` (Noise_XK_P256_AESGCM_SHA256 با CryptoKit)،
  `Framing` (PacketReader، ReplayWindow ۱۰۲۴تایی، SecureChannel)، `Messages` (JSON کنترلی + فریم صدا)، `Pairing` (QR)،
  `Link` (پروتکل Link + PolConnection: handshake و نشست)، `LinkManager` (چند انتقال، انتخاب بهترین، hysteresis ۳ثانیه)،
  `AudioCodec` (PCM16/G711u، jitter buffer).
- `Sources/App` — SwiftUI: انتقال‌ها (`TCPLink`، `BLE` = L2CAP+GATT با state restoration، `RelayLink` = WebSocket)،
  سرویس‌ها (Keychain، CallKit، AudioIO، پیامک/اعلان، مخاطبین، AppModel) و UI فارسی/RTL/تم روشن.
- `Tests/PolTests` — PolCryptoTests (بردارهای docs/PROTOCOL-VECTORS.json)، LinkTests (handshake و failover با انتقال و میزبانِ شبیه‌سازی‌شده)، MessageTests/AudioTests.

## تصمیم‌های طراحی
- هر انتقال handshakeِ مستقل دارد (هر لینک نشستِ Noise خودش را دارد)؛ LinkManager بهترینِ سالم را برای ارسال برمی‌گزیند. جابه‌جایی وسط تماس بدون قطع است چون همهٔ لینک‌ها هم‌زمان زنده‌اند.
- بسته = `len(u16) ‖ body` در همهٔ انتقال‌ها؛ در WebSocket هر بسته یک پیام باینری است.
- رله: join با JSON (`room`=هگزِ ۱۶ بایتِ relay_id، `proof`=هگزِ relay_key، `role`=client). پیش از داشتنِ pair_secret از `pair_relay_id/key` (مشتق از token) استفاده می‌شود. آدرس در تنظیمات قابل‌تغییر (پیش‌فرض `wss://pol.rahadata.ir/r`).
- PSM: ۲ بایتِ big-endian (فصل ۱۲). رله: هر پیام باینری = یک فریم؛ `joined{peer}` و `peer{up}` مدیریت می‌شود و با هر peer up handshake از نو شروع می‌شود. hello با `codecs:[1,2]`.
- PCM16 little-endian. Opus (codec=1) با AVAudioConverter اپل (۱۶kHz، ۲۴kbps، بستهٔ خام) پیاده شد و روی CI با بستهٔ libopus دیکُد و رفت‌وبرگشت می‌شود؛ PLC واقعی TODO (jitter buffer با سکوت می‌پوشاند؛ pre-skip بستهٔ اول با سکوت جبران می‌شود).
- rekey هر 2^20 پیام پیاده نشده (مرجع پایتون هم ندارد).

## تست‌شده (XCTest روی CI)
بردارهای مرجع: msg1/msg2/msg3، handshake_hash، client/host frame0، pair_secret، relay_id/key، pair_relay_id؛ پذیرشِ msg2 مرجع توسط آغازگر؛
ریپلی/بی‌ترتیبی/پنجره؛ PacketReader تکه‌تکه؛ round-trip همهٔ پیام‌های کنترلی؛ layout فریم صدا؛ جابه‌جایی TCP↔رله، hysteresis، مسیر ساکت، صدا نروی GATT، retry handshake؛ jitter buffer؛ کدک‌ها؛ پارس QR.

## تست‌نشده (نیاز به دستگاه واقعی)
CoreBluetooth/L2CAP، CallKit (زنگ، Recents، INStartCallIntent)، AVAudioEngine و کیفیتِ صدا، اعلانِ پیامک و Communication Notification (نیازمند entitlement)، پس‌زمینه (audio keep-alive و bluetooth-central)، اسکنِ QR، رله (هنوز ساخته نشده).

## dedupe رویدادها
میزبان رویدادهای کنترلی را روی همهٔ نشست‌ها می‌فرستد؛ `EventDeduper` در LinkManager تکراری‌ها را حذف می‌کند (call.in بر id، call.state بر (id،حالت)، sms.in بر (from،ts،body)، audio.start/stop بر id؛ با ended کلیدهای آن id آزاد می‌شود). CallManager هم خودش بر hostId محافظ دارد. صدا: ارسال روی بهترین مسیرِ سالمِ غیر-GATT و جابه‌جایی وسط تماس پس از hysteresis؛ دریافت از هر مسیر. تست‌ها: DedupeTests.

## صدای دانلینک و عیب‌یابی
- JitterBuffer تطبیقی: unwrap seq/ts، jitter مثلِ RFC 3550، هدف clamp(60+4×jitter+extra، 60..500)، پیش‌بافر تا هدف، با خالی‌شدن +۴۰ms و دوباره پیش‌بافر، دیررس دور ریخته می‌شود.
- PLC: AVAudioConverter با بستهٔ تهی روی دستگاه سنجیده نشد؛ از تکرارِ آخرین فریم با fade-out ۲۰ms (LossConcealer) استفاده شد (TODO: PLCِ بومیِ Opus).
- ping هر ۲ ثانیه روی همهٔ مسیرها؛ RTT مسیر فعال در تنظیمات و صفحهٔ «تشخیص» (مسیرها، آمار jitter/PLC، لاگ بدون محتوا، کپی).
- handshake در برابر فریمِ کهنهٔ صفِ رله مقاوم است (read2 اتمی؛ شکست = نادیده، حداکثر ۲۰ثانیه)؛ فریمِ دادهٔ نامعتبر لینک را نمی‌بندد.

- اعلانِ پشتیبان (Web Push): تنظیمات ← دکمهٔ باز کردنِ `https://pol.rahadata.ir/wake/#room=…&proof=…` در Safari (`PolWakeLink`، تست با بردارها) + راهنمای ۳ مرحله‌ای.

## مانده
- KeepAliveService: صدای بی‌صدا + مکانِ کم‌دقت/significant-change (کلیدها در تنظیمات، هشدار باتری)؛ bluetooth-central همیشه فعال. فقط روی دستگاه قابل‌سنجش است.
- `tools/with-optional-entitlements.sh` بیلدِ جدا با Pol.optional.entitlements (پیش‌فرض خاموش).
- P2P/ICE، PushKit/Web Push (نیاز به entitlement/کلید)، بی‌صدا کردنِ میکروفون، تماسِ ۲ خطه، نمایشِ تصویر مخاطب.
- `Pol.optional.entitlements` (calling-app/messaging-app/communication) فقط پس از بازامضا با حسابِ مناسب فعال شود.
- اتصالِ خودکار به هات‌اسپات با NEHotspotConfiguration (فعلاً راهنمای دستی).

## وضعیت بیلد
CI (macos-15) سبز با Opus و فصل ۱۲ (۴۳ تست بدون شکست). IPA: `ci-out/Pol-unsigned.ipa`. روی دستگاه واقعی هنوز اجرا نشده.
