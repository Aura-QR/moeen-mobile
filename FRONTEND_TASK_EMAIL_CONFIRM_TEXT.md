# Site + app: email confirmation link now lasts 7 days

## What changed in the backend

- The confirmation link in the «تأكيد بريدك» email now works for **7 days** instead of 60 minutes (`AUTH_VERIFICATION_EXPIRE_MINUTES`, default 10080). The email text says «صالح لمدة 7 أيام».
- When a trial is locked (`code: email_unverified`), the `message` for ministry addresses (`…moe.gov.sa`) now tells the teacher to open **outlook.office.com** with the same email and password they use for Madrasati, and to check the Junk folder.
- The bounced-email message (`code: email_bounced`) now points to the confirm page to type the correct ministry address.

Why: 97% of teachers sign up with their ministry address. Most only use it to sign in to Madrasati and open that Outlook inbox days later, when the one-hour link was already dead. 56 trial teachers (16%) were locked out this way since 29 Oct.

## What to change

### Site (`moeen_front`)

1. `src/app/verify-email/page.tsx`, the expired-link text: change «صالحة لمدة 60 دقيقة فقط» to «صالحة لمدة 7 أيام». Keep the «اطلب رابطًا جديدًا» part.
2. On the same page and in `EmailVerificationBanner`, under the «لم تصلك الرسالة؟» part, add one line for ministry addresses (the address ends with `moe.gov.sa`):
   «رسالة التأكيد في صندوق بريد الوزارة: افتح outlook.office.com وادخل بنفس البريد وكلمة المرور التي تدخل بها مدرستي. إن لم تجدها فابحث في مجلد Junk.»
   Make outlook.office.com a link that opens in a new tab.
3. Show the backend `message` as is wherever `email_unverified` / `email_bounced` is displayed. Don't replace it with a fixed text.
4. Leave `forgot-password` alone: password reset links still last 60 minutes.

### App

The same three points wherever the app shows the confirm-email screen or banner: no «60 دقيقة» text, the Outlook line for ministry addresses, and the backend `message` shown as is.

## Order of work

1. Site texts (points 1 to 3).
2. App texts.
3. Check: sign up with a ministry address, open the email link after more than one hour, and confirm it works.
