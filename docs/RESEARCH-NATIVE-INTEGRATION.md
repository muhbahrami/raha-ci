# پژوهش: یکپارچگیِ بومیِ تماس و پیامک روی iOS برای اپِ «پل»

تاریخ: ۲۰۲۶-۱۲-۱۹ · روش: جست‌وجو و خواندنِ مستنداتِ رسمیِ Apple، صفحهٔ App Store، و دو پروژهٔ متن‌بازِ هم‌خانواده (Tether و EZcall).
برچسبِ اطمینان: **[تأییدشده]** = متنِ منبعِ اولیه · **[احتمالی]** = از منبعِ ثانویه یا استنتاجِ مستقیم · **[حدس]** = دانشِ عمومی/استنباط، منبعی ندیدم.

---

## ۰) خلاصهٔ اجرایی

1. هم‌خط (HamKhat) در توضیحاتِ رسمیِ خودش **هیچ ادعایی دربارهٔ ظاهر شدن در اپِ Phone/Messagesِ iOS نکرده**؛ فقط می‌گوید اپِ خودش تماس‌ها/پیامک‌ها/مخاطبین/اخیر را نشان می‌دهد. «کار با شماره‌گیر و پیامکِ پیش‌فرضِ خودِ آیفون» ادعای کارفرماست و **در صفحهٔ App Store تأیید نشد**.
2. مکانیزمِ محتمل (و دقیقاً همانی که Tether/EZcall متن‌باز پیاده کرده‌اند): **BLE بین دو اپ + CallKit برای زنگِ بومی + اعلانِ محلی برای پیامک**. پیامک هرگز در اپِ Messagesِ آیفون نمی‌نشیند.
3. «Default Calling App» (iOS 18.2+) **جهانی است و ربطی به EU ندارد** [تأییدشده/احتمالی]؛ تنها چیزی که EU-only است «Default Dialer» و «Default Carrier Messaging» (iOS 26) است که برای ما لازم نیست.
4. بلوتوثِ کلاسیک (HFP/MAP) برای ما **عملی نیست**: آیفون نقشِ مصرف‌کنندهٔ HFP/MAP ندارد.
5. ترکیبِ پیشنهادی: **BLE (GATT/L2CAP) + CallKit + Default Calling App (`tel:`) + Communication Notifications با پاسخِ سریع + CXCallDirectoryProvider برای نامِ مخاطب**. پیامک در اپِ خودمان؛ کانالِ `im:`/Default Messaging فقط برای باز کردنِ گفتگوی خودمان است نه جایگزینیِ Messages.

---

## ۱) هم‌خط دقیقاً چه می‌کند؟

### آنچه تأیید شد
منبع: [صفحهٔ App Store (id6846485316)](https://apps.apple.com/app/id6846485316) — **[تأییدشده]**
- سازنده: Code Wave Developer Ltd؛ رایگان؛ دستهٔ Productivity؛ ۴٫۶ مگابایت؛ iOS 16.0+؛ زبان‌ها: انگلیسی، عربی، فرانسه، آلمانی، فارسی، اسپانیایی.
- شرح: از سیم‌کارتِ یک گوشیِ اندرویدیِ نزدیک (با اپِ «HamKhat Host») از راهِ بلوتوث استفاده می‌کند؛ پاسخ به تماس، تماسِ خروجی، دیدنِ مخاطبین و اخیر، خواندن/پاسخ به پیامک، کپیِ یک‌لمسیِ کدِ تأیید، جست‌وجو و پین.
- «ارتباط مستقیم و رمزشده از راهِ بلوتوث، بدونِ سرورِ ابری». پیوندِ اولیه با **اسکنِ QR**.
- برچسبِ حریم: «هیچ داده‌ای جمع نمی‌کند» (تأییدنشده توسط Apple).
- یک امتیازِ ۵٫۰ و صفر نظر → بسیار نوپا؛ **نظرِ کاربری برای تحلیل وجود نداشت**.
- سایتِ `hamkhat.app` فقط شعارِ «Your second line, on iPhone.» را داد؛ جزئیاتِ فنی نیافتم. (`hamkhat.app/privacy` را واکشی نکردم.)

### آنچه نیافتم
- فهرستِ entitlement/permission/URL-schemeِ هم‌خط: **نیافتم** (باید از IPA/باینری استخراج شود؛ ما نخواستیم باینری رقیب را باز کنیم).
- ویدئو/ریلز/تلگرامِ سازنده: **نیافتم**. جست‌وجوی فارسی هم چیزِ مرتبطی نداد (فقط «هم‌پیام» که محصولِ دیگری با وبِ سافاری است).
- اینکه در Recents یا Messages بنشیند: **نیافتم**.

### نتیجه‌گیریِ فنی (**[احتمالی]**، بر پایهٔ دو پروژهٔ هم‌مکانیزم)
متنِ App Store (QR، بلوتوث رمزشده بدون سرور، «Host» اندروید، iOS 16+، اپِ ۴٫۶ مگی) دقیقاً با معماریِ زیر می‌خواند:
- [Tether](https://github.com/amirwmr/tether) (README و ویکی): BLE با L2CAP/GATT، پیوندِ QR با کلیدِ عمومی، P-256 + AES-GCM، «Bluetooth's own pairing is not used»، روی iOS **CallKit** (زنگ/پاسخ/رد/hold/mute)، میان‌بُرِ Shortcuts، **پیش‌فرضِ `tel:` در iOS 18.2+ (نیازمندِ حسابِ توسعه‌دهندهٔ پولی)**، نمایشِ اختیاریِ تماس در **Recents**، پیامک‌ها «**در اپِ Messages نمی‌نشینند**» و فقط اعلان + پاسخِ سریع. صدای تماس روی اندروید با APIهای غیرمعمول/shell (adb بی‌سیم) گرفته/تزریق می‌شود و وابسته به مدلِ گوشی است.
- [EZcall](https://github.com/ehsatn/EZcall/wiki): BLE، CallKit، **PushKit** برای بیدارکردنِ آیفون از راهِ اینترنت وقتی BLE قطع است، SwiftUI، اعلان برای پیامک، صدای تماس «بسته به مدلِ فرستنده» و گاهی یک‌طرفه.

پس پاسخِ پرسشِ ۱: **احتمالاً CallKit (زنگ بومیِ تمام‌صفحه + ورودیِ Recents) + اعلانِ بومی؛ نه ادغام در اپِ Messages**. اگر هم‌خط ادعای «شماره‌گیرِ پیش‌فرض» دارد، معنیِ دقیقش احتمالاً «Default Calling App برای `tel:`» است (بخشِ ۲) نه جایگزینیِ اپِ Phone. **[احتمالی]**

---

## ۲) iOS 18.2+ Default Apps (تماس و پیام)

### تأییدشده از مستنداتِ Apple
منبع: [Default apps updates](https://developer.apple.com/documentation/updates/defaultapps.md)
- **iOS/iPadOS 18.2+**: کاربر می‌تواند اپی غیر از Phone/FaceTime را برای تماس انتخاب کند؛ آن اپ `tel:` را می‌گیرد (مثلاً لمسِ شماره در کارتِ مخاطب). **[تأییدشده]**
- **iOS/iPadOS 18.2+**: کاربر اپی غیر از Messages را برای پیام انتخاب می‌کند؛ سیستم با لمسِ لینکِ `im:` آن را باز می‌کند. **[تأییدشده]**
- تنظیمات: Settings → Apps → Default Apps. **[احتمالی]** (منبعِ ثانویه: [Tom's Guide](https://www.tomsguide.com/phones/iphones/how-to-change-your-default-iphone-apps-on-ios-18-2)، [Digital Trends](https://digitaltrends.com/?p=3752474) از طریقِ جست‌وجو). API: `openDefaultApplicationsSettingsURLString`.

### منطقه: جهانی؟
- خبرِ بتای 18.2 (MacRumors/BGR/PhoneScoop و ...): ابتدا EU-only برنامه‌ریزی شده بود، سپس Apple اعلام کرد **برای همهٔ کاربرانِ جهان** در دسترس است. **[احتمالی]** (چند رسانه؛ متنِ اعلامیهٔ Apple را مستقیم نخواندم). نمونه: [MacRumors](https://www.macrumors.com/2024/10/23/ios-18-2-default-apps-section/)، [PhoneScoop](https://www.phonescoop.com/articles/article.php?a=23381).
- در مستنداتِ entitlementهای `calling-app` و `messaging-app` **هیچ محدودیتِ منطقه‌ای ذکر نشده** (فقط iOS 18.2+). **[تأییدشده]** ([calling-app](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.developer.calling-app.md)، [messaging-app](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.developer.messaging-app.md))
- Tether در README می‌گوید در iOS 18.2+ با حسابِ توسعه‌دهندهٔ پولی پیش‌فرضِ `tel:` می‌شود، بدون ذکرِ EU. **[احتمالی]**
- اینکه با کشور/region ِ ایران یا تنظیمِ region دیگر در عمل کار می‌کند: **آزمایش نکردم و منبعی نیافتم**. بر پایهٔ بالا گمان می‌رود به region وابسته نیست. **[حدس]**

### Entitlement و Info.plist برای Default Calling App
منبع: [Preparing your app to be the default calling app](https://developer.apple.com/documentation/callkit/preparing-your-app-to-be-the-default-calling-app.md) **[تأییدشده]**
- `com.apple.developer.calling-app` = true (قابلیتِ «Default Calling App» در Xcode).
- `UIBackgroundModes` شاملِ `voip`.
- لینک به CallKit یا LiveCommunicationKit.
- اپ `tel:` را به‌صورتِ `NSUserActivity`/`INStartCallIntent` می‌گیرد (`scene(_:continue:)` و `startCallHandle`)؛ fallbackِ اختیاری `telephony:` (فقط پس از اقدامِ صریحِ کاربر).
- برای Default Messaging: `com.apple.developer.messaging-app` + URL type با scheme برابر `im` (فرمتِ `im:NUMBER` همانندِ `sms:NUMBER`، بدونِ متن) + fallback به `sms:` ([مستند](https://developer.apple.com/documentation/messages/preparing-your-app-to-be-the-default-messaging-app.md)). **[تأییدشده]**

### آیا نیازِ تأییدِ اپل دارد؟
- در صفحهٔ entitlement ذکر نشده که «managed entitlement/درخواستِ ویژه» است (برخلافِ `com.apple.developer.web-browser` که صراحتاً managed است). Xcode آن را به‌صورتِ Capability اضافه می‌کند. **[احتمالی]** که از capabilityهای self-service است؛ تأییدِ قطعی را فقط ساختِ پروفایل در Developer Portal می‌دهد. برای ارسال به App Store Connect شرط‌ها در بالا آمد.
- مسیرِ App Store: ریسکِ review دارد (اپ باید واقعاً «سرویس تماس» ارائه دهد). نمی‌توان از قبل سنجید. **[حدس]**

### iOS 26 (Dialer و Carrier Messaging)
- `com.apple.developer.dialing-app` (iOS 26+): [مستند](https://developer.apple.com/documentation/livecommunicationkit/preparing-your-app-to-be-the-default-dialer-app.md): برای **تست** حسابِ توسعه‌دهنده باید **در EU ثبت شده** و دستگاه **در EU** باشد؛ با LiveCommunicationKit تماسِ **سلولار** شروع می‌کند و تاریخچهٔ تماس می‌خواند. **[تأییدشده]** اینکه کاربرِ نهایی هم باید EU باشد، متنِ این صفحه نیست ولی تاپیکِ [Apple Forums 798174](https://developer.apple.com/forums/thread/798174) همین پرسش را بی‌پاسخ دارد. **[احتمالی]**
- `com.apple.developer.carrier-messaging-app` + TelephonyMessagingKit: «ارسالِ SMS/RCS/MMS روی شبکهٔ اپراتور»؛ **کاربران باید حسابِ EU و دستگاه در EU داشته باشند**؛ تست در همهٔ مناطق با پروفایلِ ویژهٔ Apple. **[تأییدشده]** ([مستند](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.developer.carrier-messaging-app.md))
- نتیجه: این دو برای «پل» **بی‌مصرف و غیرقابل‌دسترس** هستند (ما سیم‌کارتِ آیفون نداریم و کاربرانمان ایران‌اند). وضعیتِ iOS 26 در مستنداتِ Dec 2025: ژاپن فقط ناوبری و بازارچه گرفت، نه تماس/پیام. **[تأییدشده]**

### re-signing (enterprise/ad-hoc/سیب‌اپ/سیبچه/اناردونی)
- **منبعی ندیدم.** استنباطِ فنی: entitlementها در provisioning profile امضا می‌شوند؛ `calling-app` را فقط وقتی می‌شود حفظ کرد که پروفایلِ نصب‌شده آن را مجاز کند. بازامضا با گواهیِ ثالث (store‌های ایرانی که معمولاً پروفایلِ enterprise/wildcard دارند) این entitlement را احتمالاً **حذف می‌کند یا نصب شکست می‌خورد** و Default Apps خالی می‌ماند. **[حدس]** باید با یک IPA آزمایشی روی هر ابزارِ توزیع سنجید.
- توزیع با Sideloadهای عمومی (AltStore/SideStore/Sideloadly) با Apple IDِ شخصی: Tether می‌گوید کار می‌کند ولی «پیش‌فرضِ `tel:`» حسابِ پولی می‌خواهد و حسابِ رایگان هر ۷ روز باید refresh شود. **[احتمالی]**
- `PushKit`/VoIP entitlementِ پایه و `voip` background mode ندارای مجوزِ ویژه‌اند (خودکار در Capability)، ولی اعلانِ push نیازمندِ گواهیِ APNs روی Bundle ID خودمان است؛ با بازامضای Bundle IDِ دیگر کار نمی‌کند. **[احتمالی]**

---

## ۳) CallKit

منابع: [PushKit/VoIP](https://developer.apple.com/documentation/pushkit/responding-to-voip-notifications-from-pushkit.md)، [includesCallsInRecents](https://developer.apple.com/documentation/callkit/cxproviderconfiguration/includescallsinrecents.md)، [Communication notifications](https://developer.apple.com/documentation/usernotifications/implementing-communication-notifications.md).

| موضوع | واقعیت | اطمینان |
|---|---|---|
| `CXProviderConfiguration.includesCallsInRecents` | پیش‌فرض `true`؛ تماس پس از پایان در Recentsِ سیستم می‌آید (iOS 11+) | تأییدشده |
| Recents → تماسِ دوباره | با `INStartCallIntent` (callRecordToCallBack) اپ فراخوانده می‌شود؛ باید `NSUserActivityTypes` شاملِ `INStartCallIntent` باشد | تأییدشده (مستندِ ارتباطات) / احتمالی برای جزئیاتِ Recents |
| `CXCallDirectoryProvider` | افزونه برای شناساییِ شماره (نامِ تماس‌گیرنده) و بلاک؛ کاربر باید در Settings فعالش کند؛ دادهٔ لازم را اپ ازپیش پر می‌کند (شماره‌ها را مرتب‌شده می‌دهد) | تأییدشده (کلاس) / حدس برای جزئیاتِ تنظیمات |
| پیش‌زمینه بدون PushKit | بدون PushKit اپ در پس‌زمینه معلق می‌شود؛ BLEِ `bluetooth-central` در Info.plist اجازهٔ بیدارشدن با رویدادِ بلوتوث را می‌دهد و از آن می‌توان `reportNewIncomingCall` زد. اما iOS 13+ هر بیدارشدنِ PushKit **باید** به CallKit گزارش دهد وگرنه سیستم اپ را قطع می‌کند | تأییدشده (قاعدهٔ PushKit) / حدس (کارکردِ پایدارِ bluetooth-central برای زنگ) |
| entitlement ویژه برای VoIP | برای CallKit و PushKit نوعِ VoIP **مجوزِ ویژه نمی‌خواهد**؛ فقط Capabilityِ Push و `voip` background mode. «خارج از چین و بدونِ تأییدِ جدا» | احتمالی |
| محدودیتِ مهم | CallKit فقط UIِ تماس را می‌دهد؛ **صدا را خودِ اپ باید منتقل کند** (AVAudioSession `playAndRecord`، `voiceChat`) و iOS گوشیِ دیگر را نمی‌شناسد | تأییدشده (مفهومی) |

تله‌ها: اگر `reportNewIncomingCall` بعد از PushKit صدا زده نشود، اپ بن می‌شود؛ تماس‌های زنده ولی «شبه‌سلولار» در سیستم چون `supportedHandleTypes = [.phoneNumber]` باشد در Recents با شماره دیده می‌شوند.

---

## ۴) بلوتوث: جدولِ نقش‌ها

منبع پروفایل‌ها: [Apple: Bluetooth profiles iOS/iPadOS support](https://support.apple.com/HT204387) **[تأییدشده]**: HFP 1.8، PBAP 1.2، A2DP، AVRCP، PAN، HID، **MAP 1.4** («در خودروهای متصل: اعلان، پاسخ، نوشتن، مرورِ صندوق»)، WiAP (MFi).
منبع ANCS: [Apple ANCS spec](https://developer.apple.com/library/content/documentation/CoreBluetooth/Reference/AppleNotificationCenterServiceSpecification/Specification/Specification.html): سرویسِ BLE با UUID `7905F431-B5CE-4E99-A40F-4B1E122D00D0`؛ **iOS = Notification Provider، لوازم جانبی = Notification Consumer**. **[تأییدشده]**

| سناریو | نقشِ iPhone | نقشِ Android | ممکن؟ | اطمینان |
|---|---|---|---|---|
| iPhone مثلِ «هنذزفریِ گوشیِ اندروید» (HFP-HF روی iPhone) | HF (مصرف‌کننده) | AG | **خیر**. پروفایلِ مستندِ iOS برای HFP، نقشِ AG برای اتصال به هدست/خودرو است؛ iOS نقشِ HF را برای اتصال به گوشیِ دیگر ارائه نمی‌دهد | تأییدشده برای AG / حدس برای نبودِ HF |
| اندروید به‌عنوان HFP-AG به هدستِ «آیفون» | — | AG | معنا ندارد چون آیفون HF نیست | حدس |
| MAP: iPhone مصرف‌کنندهٔ پیامکِ اندروید (MCE) | MCE | MSE | **خیر**. Apple فقط MAP را «برای خودرو» (iPhone = سرور) فهرست می‌کند؛ نقشِ مشتری در iOS مستند نیست | احتمالی |
| PBAP: iPhone مخاطبینِ اندروید را بگیرد | PCE | PSE | خیر (iOS سرورِ PBAP است) | احتمالی |
| ANCS: اندروید اعلانِ آیفون را بخواند | NP | NC | **بله ولی جهتِ معکوس** (اندروید اعلانِ آیفون را می‌خواند، نه برعکس) | تأییدشده |
| برعکسِ ANCS: اعلان‌های اندروید در آیفون با اعلانِ سیستمی | — | — | هیچ سرویسِ سیستمی نیست؛ فقط اپِ ما اعلانِ محلی/push می‌سازد | احتمالی |
| BLE بین دو اپِ خودمان (GATT/L2CAP CoC) | Central (CoreBluetooth) | Peripheral (advertiser + GATT server) | **بله، عملی** — همان که Tether/EZcall می‌کنند | تأییدشده (در منابعِ آن دو پروژه) |
| Classic RFCOMM/SPP بین اپ‌ها | — | — | iOS دسترسیِ RFCOMM جز MFi ندارد | حدس (دانشِ عمومی؛ منبع نیافتم) |
| Wi‑Fi/هات‌اسپات | هر دو | هر دو | بله، برای داده/صدا (Multipeer یا TCP محلی؛ iOS 14+ نیازمندِ مجوزِ Local Network) | احتمالی |

«Share System Notifications / Show Notifications»: در تنظیماتِ بلوتوثِ آیفون برای ساعت/خودرو این کلید وجود دارد و از ANCS/MAP استفاده می‌کند. منبعِ مستقیمی در این پژوهش نیافتم؛ فقط ANCS تأیید شد. **[حدس برای نامِ دقیقِ تنظیمات]**

نتیجه: **تنها مسیرِ واقعاً عملی «اپِ iOS ↔ اپِ Android روی BLE» است**، و iOS هیچ‌جا اجازه نمی‌دهد خودِ سیستم تماس/پیامکِ یک گوشیِ دیگر را «بومی» نمایش دهد.

صدای تماس (سخت‌ترین بخش): اندروید برای ضبط/تزریقِ صدای تماسِ سلولار API عمومی ندارد؛ Tether از **shell/adb بی‌سیم یا root و ترفندهای وابسته به مدل** استفاده می‌کند و EZcall «بسته به مدل» می‌گوید و گاهی طرفِ مقابل صدای آیفون را نمی‌شنود. HamKhat برای صدا هم چیزی نگفته. **[تأییدشده برای Tether/EZcall، روشِ هم‌خط نامعلوم]**

---

## ۵) پیامک روی iOS

- **Communication Notifications**: [مستند](https://developer.apple.com/documentation/usernotifications/implementing-communication-notifications.md) — Capability «Communication Notifications» + `NSUserActivityTypes` شاملِ `INSendMessageIntent`؛ اپ `INSendMessageIntent` می‌سازد، `INInteraction.donate()` می‌زند، سپس `content.updating(from:)` در **Notification Service Extension**؛ ظاهرِ اعلان: آواتار/نامِ فرستنده؛ می‌تواند از Focus رد شود با `notifyRecipientAnyway`. **[تأییدشده]**
- **پاسخ از خودِ اعلان**: `UNTextInputNotificationAction` در category (معرفیِ عمومیِ UserNotifications؛ در این پژوهش مستندش را نخواندم) **[احتمالی]**؛ Tether هم «quick reply» دارد **[تأییدشده برای Tether]**.
- **Messages نمی‌شود**: Tether: «iOS allows no app to do that» (قرار دادنِ پیام در Messages). **[تأییدشده برای ادعای Tether؛ احتمالی به‌عنوان حقیقتِ iOS]**
- **Default Messaging App**: فقط لینکِ `im:` (و `sms:`، فرمتِ یکسان) را به اپِ ما می‌دهد. فرمتِ `im:NUMBER` **نباید متن داشته باشد**. پس برای «کلیکِ روی شماره → باز شدنِ گفتگو در پل» کاربردی است، نه برای دریافتِ پیامک‌های سیستمی. **[تأییدشده]**
- محدودیت‌ها: بیدارشدنِ اپ برای پیامکِ جدید باید با BLE (bluetooth-central) یا push باشد؛ اعلانِ push از سرورِ خودمان یعنی پیامک از سرور بگذرد (حریمِ خصوصی). Tether: MMS/RCS/گروهی ندارد. **[تأییدشده برای Tether]**
- کدهای تأیید (OTP): iOS خودکار `oneTimeCode` را فقط از SMSِ خودِ Messages پر می‌کند؛ برای پیامکِ ما باید دکمهٔ «کپی» بگذاریم (هم‌خط هم «کپیِ یک‌لمسی» دارد). **[حدس/دانشِ عمومی]**

---

## ۶) کدام ترکیب برای ما عملی‌تر است؟

### معماریِ پیشنهادی
1. **حمل**: BLE. اندروید «Host» (foreground service، GATT/L2CAP)، آیفون CoreBluetooth central با `bluetooth-central`. پیوند با QR (کلیدِ عمومی + توکن) و رمزِ خودمان روی اتصال (مثلِ Tether: P‑256 + AES‑GCM). **[احتمالی]** (الگو از Tether)
2. **تماسِ ورودی**: اپِ آیفون `CXProvider.reportNewIncomingCall` (CallKit) → UIِ بومی/تمام‌صفحه؛ `includesCallsInRecents = true`.
3. **تماسِ خروجی**: Default Calling App (`com.apple.developer.calling-app`، `UIBackgroundModes: voip`) → لمسِ شماره در مخاطبین/Phone به اپِ ما می‌رسد → `CXStartCallAction`.
4. **شناساییِ مخاطب**: `CXCallDirectoryProvider` برای نمایشِ نامِ اندروید روی تماسِ عادیِ آیفون (اختیاری).
5. **پیامک**: اپِ خودمان + Communication Notifications (NSE) + پاسخِ متنیِ اعلان؛ `im:`/`sms:` به اپِ ما با Default Messaging (اختیاری).
6. **صدا**: بزرگ‌ترین ریسکِ فنی (بخشِ ۴): فازِ اول فقط «زنگ و پاسخ/رد/قطع» بدونِ صدا؛ صدا را روی اندرویدِ 13+ با مسیرهای وابسته به مدل، در مرحلهٔ جدا و با ماتریسِ دستگاه. **[احتمالی]**

### تله‌ها
| تله | توضیح | اطمینان |
|---|---|---|
| بازامضا | entitlement (`calling-app`، `push`/VoIP) با گواهیِ enterprise/wildcard ممکن است حذف شود؛ APNs به Bundle ID و Team وابسته است | حدس |
| بدونِ اینترنتِ سرور | بدونِ PushKit وقتی اپ kill شده، فقط با تعاملِ کاربر دوباره بالا می‌آید (EZcall هم می‌گوید «پس از force-quit باید دستی باز شود») | تأییدشده (EZcall) |
| قانونِ PushKit | هر push باید به CallKit گزارش شود؛ اگر CallKit را نداشته باشید PushKit مجاز نیست (iOS 13+) | تأییدشده |
| Review | اپی که صرفاً «رلهٔ سیم‌کارتِ دیگر» است و `voip` دارد ممکن است در App Store رد شود؛ در بازارچه‌های ایرانی review کم‌تر ولی بازامضا مشکل‌ساز | حدس |
| Default Calling | کاربر باید دستی در Settings انتخابش کند؛ اگر انتخاب نکند فقط CallKit ورودی داریم | تأییدشده (مسیر) |
| iOS 26 Dialer/Carrier | EU-only؛ روی آن حساب نکنیم | تأییدشده |
| Android Host | Android 13+ برای صدا، و فروشندگانِ مختلف رفتارِ متفاوت؛ عرضه از Play ممکن نیست برای ترفندهای adb (Tether فقط GitHub Releases) | تأییدشده (Tether) |
| پیامک در Messages | غیرممکن؛ باید به مشتری صریح گفته شود | احتمالی |
| `bluetooth-central` | ممکن است iOS پس از مدتی اتصال را قطع/اپ را معلق کند؛ باید با state restoration (`CBCentralManagerOptionRestoreIdentifierKey`) و اعلانِ محلی جبران شود | حدس (دانشِ عمومی CoreBluetooth؛ در این پژوهش نخواندم) |

### توصیهٔ فاز‌بندی
- **فاز ۱ (MVP)**: BLE + QR، پیامک در اپ + Communication Notification با پاسخ، کپیِ OTP، مخاطبین/اخیر.
- **فاز ۲**: CallKit ورودی/خروجی بدونِ صدا (زنگِ بومی، پاسخ/رد از آیفون روی اندروید)، Default Calling App، Call Directory.
- **فاز ۳**: صدای تماس (ماتریسِ مدل‌ها)، PushKit اختیاری از راه رلهٔ اینترنتی.

---

## ۷) فهرستِ پرسش‌های بی‌پاسخ (نیاز به آزمایش)
1. آیا هم‌خط در Recents ثبت می‌شود، `tel:` پیش‌فرض است، و صدا چطور حل شده؟ (باید باینری/نصبِ واقعی بررسی شود؛ ما چنین کاری نکردیم.)
2. آیا Default Calling App روی آیفونِ کاربرانِ ایران (region = Iran) در Settings دیده می‌شود؟
3. آیا `com.apple.developer.calling-app` در provisioning profileِ بازامضا (سیب‌اپ/سیبچه/اناردونی) سالم می‌ماند؟
4. آیا Developer Portal برای `calling-app` تأییدِ دستیِ Apple می‌خواهد؟

## منابع
- [App Store: HamKhat](https://apps.apple.com/app/id6846485316) · [hamkhat.app](https://hamkhat.app)
- [Default apps updates](https://developer.apple.com/documentation/updates/defaultapps.md)
- [Default calling app](https://developer.apple.com/documentation/callkit/preparing-your-app-to-be-the-default-calling-app.md) · [Default dialer app](https://developer.apple.com/documentation/livecommunicationkit/preparing-your-app-to-be-the-default-dialer-app.md) · [Default messaging app](https://developer.apple.com/documentation/messages/preparing-your-app-to-be-the-default-messaging-app.md)
- entitlements: [calling-app](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.developer.calling-app.md) · [messaging-app](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.developer.messaging-app.md) · [dialing-app](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.developer.dialing-app.md) · [carrier-messaging-app](https://developer.apple.com/documentation/BundleResources/Entitlements/com.apple.developer.carrier-messaging-app.md)
- [Apple Forums 798174 (Default Dialer EU)](https://developer.apple.com/forums/thread/798174) · [Forums 772066](https://developer.apple.com/forums/thread/772066)
- [PushKit/VoIP](https://developer.apple.com/documentation/pushkit/responding-to-voip-notifications-from-pushkit.md) · [Communication notifications](https://developer.apple.com/documentation/usernotifications/implementing-communication-notifications.md) · [includesCallsInRecents](https://developer.apple.com/documentation/callkit/cxproviderconfiguration/includescallsinrecents.md) · [CXCallDirectoryProvider](https://developer.apple.com/documentation/callkit/cxcalldirectoryprovider.md)
- [Bluetooth profiles (Apple)](https://support.apple.com/HT204387) · [ANCS spec](https://developer.apple.com/library/content/documentation/CoreBluetooth/Reference/AppleNotificationCenterServiceSpecification/Specification/Specification.html)
- [Tether](https://github.com/amirwmr/tether) ([wiki](https://github.com/amirwmr/tether/wiki)) · [EZcall wiki](https://github.com/ehsatn/EZcall/wiki)
- خبرِ Default Apps: [MacRumors](https://www.macrumors.com/2024/10/23/ios-18-2-default-apps-section/) · [PhoneScoop](https://www.phonescoop.com/articles/article.php?a=23381)
