import QtQuick
import QtTest
import "../../modules/common/functions/NotificationCode.js" as NotificationCode

TestCase {
    name: "NotificationCode"

    function test_extract_data() {
        return [
            { tag: "sms", summary: "+44 7700 900000", body: "Your OTP is 001234. Never share it.", expected: "001234" },
            { tag: "in-title", summary: "Your sign-in code is 04891", body: "Valid for 10 minutes.", expected: "04891" },
            { tag: "in-body", summary: "Verification code", body: "00001234", expected: "00001234" },
            { tag: "reversed", body: "G-123456 is your Google verification code.", expected: "123456" },
            { tag: "reversed-otp", body: "012345 is your Amazon OTP. Do not share it.", expected: "012345" },
            { tag: "grouped", body: "Your login code: 001-002", expected: "001002" },
            { tag: "split", body: "One-time password: 00 11 22", expected: "001122" },
            { tag: "bare", body: "Code: 0080", expected: "0080" },
            { tag: "short", body: "Your code is 0090", expected: "0090" },
            { tag: "two-factor", body: "2FA: 0001 2023", expected: "00012023" },
            { tag: "mixed", body: "Your security code is 7A3C2.", expected: "7A3C2" },
            { tag: "italian", body: "Il tuo codice di verifica è 034\u202f325.", expected: "034325" },
            { tag: "italian-reversed", body: "1098 è il tuo codice di accesso", expected: "1098" },
            { tag: "german", body: "Dein Bestätigungscode lautet: 003 944", expected: "003944" },
            { tag: "german-reversed", body: "004955 ist dein Sicherheitscode.", expected: "004955" },
            { tag: "french", body: "Votre code de vérification est 008002.", expected: "008002" },
            { tag: "spanish", body: "Tu código de verificación es 817372.", expected: "817372" },
            { tag: "markup", body: "Your verification code is <b>031&nbsp;102</b><br/>Never share.", expected: "031102" },
            { tag: "kdeconnect", body: "&amp;lt;b&amp;gt;OTP&amp;lt;/b&amp;gt;: &lt;b&gt;001234&lt;/b&gt;", expected: "001234" },
            { tag: "repeated", summary: "OTP: 0834", body: "Your code is 0834", expected: "0834" },
            { tag: "other-numbers", body: "Order 102837. Login code: 028174. Call 555-1234 for help.", expected: "028174" },
            { tag: "google", body: "Your Google verification code is G-018921", expected: "018921" },
            { tag: "apple", body: "Your Apple ID code is: 042127.", expected: "042127" },
            { tag: "whatsapp", body: "WhatsApp code 012-498\nDon't share this code.", expected: "012498" },
            { tag: "steam", body: "Your Steam Guard code is: 0Z8GU", expected: "0Z8GU" },
            { tag: "digits", body: "Verification code: 0 1 2 3 4 5", expected: "012345" },
            { tag: "ltr", body: "Your login code: \u2066004528\u2069", expected: "004528" },
            { tag: "app-hash", body: "<#> 007410 is your verification code.\nABcd12Abcd", expected: "007410" },
            { tag: "two-step", body: "Two-step verification code: 004928.", expected: "004928" },
            { tag: "german-login", body: "Dein Login-Code ist 978532.", expected: "978532" },
            { tag: "iti", body: "Il codice è 04983.", expected: "04983" },
            { tag: "italian-service-qualified", summary: "Gmail", body: "Google: Il tuo codice di verifica Google è 482910", expected: "482910" },
            { tag: "for-account-qualified", summary: "GitHub", body: "Verification code for GitHub: 739104", expected: "739104" },
            { tag: "german-for-qualified", summary: "Amazon", body: "Dein Bestätigungscode für Amazon lautet 582910.", expected: "582910" },
            { tag: "french-service-qualified", summary: "Gmail", body: "Code de vérification Google : 619204", expected: "619204" },
            { tag: "security-pin", summary: "Interactive Brokers", body: "Your security PIN is 849201.", expected: "849201" },
            { tag: "discount", body: "202506 is your coupon code." },
            { tag: "not-a-code", body: "Your postcode is 42020." },
            { tag: "too-long-grouped", body: "Verification code: 0 1 2 3 4 5 6 7 8 9" },
            { tag: "truncated", body: "x".repeat(8190) + " OTP: 1234" },
            { tag: "representation", body: "Your code is 013409. OTP: 013 409", expected: "013409" },
            { tag: "ambiguous", summary: "OTP: 0834", body: "Your code is 1293" },
            { tag: "no-message" },
            { tag: "no-context", body: "The job completed at 1234" },
            { tag: "order", body: "Your order code is 123456" },
            { tag: "promo", body: "Use discount code 2024 at the checkout." },
            { tag: "error", body: "Error code: 810230" },
            { tag: "account", body: "Verification failed for account ending in 8800." },
            { tag: "passphrase", body: "Your password is ABC123" },
            { tag: "name", body: "Your login code is EXPIRED" },
            { tag: "url", body: "Login code: https://auth.example/otp/123456" },
            { tag: "query", body: "https://example.org/?otp=012345" },
            { tag: "anchor", body: '<a href="https://example.org/?otp=123456">Verify login</a>' },
            { tag: "phone", body: "OTP: +44 7700 900000" },
            { tag: "split-phone", body: "OTP: 123-456-7890" },
            { tag: "phone-sender", summary: "+39 1234 5678", body: "OTP requested." },
            { tag: "date", body: "Your login code: 2026-09-01" },
            { tag: "price", body: "OTP: 1234.00 GBP" },
            { tag: "substring", body: "OTP: a12345678b" },
            { tag: "too-short", body: "OTP: 010" },
            { tag: "long", body: "OTP: 0123456789" }
        ]
    }

    function test_extract(data) {
        compare(NotificationCode.extract(data.summary, data.body), data.expected || "")
    }
}
