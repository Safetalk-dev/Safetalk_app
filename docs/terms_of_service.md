# SafeTalk — Terms of Service

> ⚠️ **SUPERSEDED DRAFT — NOT THE PUBLISHED TERMS (29 December 2026).** This July 2026 template is unreviewed and conflicts with the shipped closed-beta app. The currently published Terms of Service are in the website repo at `safe_talk/app/tos/page.tsx` (effective July 14, 2026; updated December 16, 2026). Key conflicts below: beta sessions are **free** (no ₹150 checkout), **no video calling**, encrypted messages are **retained** in Firestore (not deleted on session completion), bank payouts are **hard-disabled**, and email/password registration is supported alongside Google SSO. See [Operations Handover Brief](./operations_handover_brief.md).

**Effective Date:** July 14, 2026
**Last Updated:** July 14, 2026

These Terms of Service ("Terms") govern your use of the SafeTalk mobile application ("App") operated by SafeTalk ("we", "us", or "our"). By using the App, you agree to these Terms.

---

## 1. Service Description

SafeTalk is a peer counseling and therapy platform that connects individuals seeking emotional support ("Seekers") with certified peer helpers and licensed therapists ("Counselors"). The App facilitates anonymous, encrypted communication sessions via messaging, voice calls, and video calls.

**SafeTalk is not a crisis or emergency service.** If you are experiencing a medical emergency or are in immediate danger, please contact your local emergency services (112 in India) or a crisis helpline.

---

## 2. Eligibility

You must be at least **18 years of age** to use SafeTalk. By creating an account, you represent and warrant that you meet this requirement.

---

## 3. Account Registration

- You must register using a valid Google account via Single Sign-On (SSO)
- You are responsible for maintaining the security of your account
- You must not share your account credentials with others
- You must notify us immediately of any unauthorized use of your account

---

## 4. Session Terms

### 4.1 Pricing
**[SUPERSEDED — closed beta is free; no in-app checkout; no video calling.]** ~~All counseling sessions are priced at a unified rate of ₹150 (Indian Rupees) per session, regardless of the communication mode: Messaging 10 minutes / Voice Call 10 minutes / Video Call 7 minutes.~~

### 4.2 Payments
**[SUPERSEDED — Razorpay is wired for a future paid mode only and is inactive in beta.]** ~~Payments are processed through Razorpay. All transactions are final. Refunds may be issued at our sole discretion in cases of technical failure where a session could not be established.~~

### 4.3 Anonymity
Seekers are assigned temporary, randomized monikers during sessions. Your real identity is not disclosed to Counselors.

### 4.4 Session Data
**[PARTLY SUPERSEDED]** ~~Session conversations are not permanently stored. Message data is automatically deleted upon session completion.~~ Encrypted chat messages are stored in Firestore `sessions/{id}/messages` indefinitely and decrypted in history; no 30-day purge job exists. Counselor case notes are encrypted locally on the Counselor's device and are not accessible to SafeTalk.

---

## 5. Counselor Terms

### 5.1 Peer Helpers
Peer helpers provide emotional support and active listening. They are not licensed mental health professionals and do not provide clinical diagnoses or medical advice.

### 5.2 Licensed Therapists
Licensed therapists must provide valid clinical credentials (e.g., LCSW, LPC, or equivalent) for verification. Therapists are responsible for maintaining their licensure and professional standards.

### 5.3 Payouts
**[SUPERSEDED]** ~~Payout details, rates, and schedules are documented in the Counselor dashboard.~~ Bank payouts are hard-disabled (`PAYOUTS_ENABLED = false`); beta credits ₹5/min to `ledgers/{uid}.pendingPayout` as simulated accounting only, with no payable schedule or real bank transfer.

---

## 6. Prohibited Conduct

You agree not to:
- Use the App for any illegal or unauthorized purpose
- Harass, threaten, or abuse other users
- Share explicit, violent, or harmful content
- Attempt to identify or deanonymize other users
- Circumvent the App's security or encryption systems
- Use the App to provide unlicensed medical diagnoses
- Create multiple accounts or impersonate another person
- Reverse-engineer, decompile, or disassemble the App

---

## 7. Content and Intellectual Property

All content, design, code, and branding within SafeTalk — including the glassmorphic interface, encryption systems, and matching algorithms — are the intellectual property of SafeTalk. You may not copy, modify, distribute, or create derivative works without our written consent.

---

## 8. Limitation of Liability

SafeTalk is provided "as is" without warranties of any kind. We do not guarantee:
- The availability of Counselors at any given time
- The quality or outcome of counseling sessions
- Uninterrupted or error-free service

To the maximum extent permitted by law, SafeTalk shall not be liable for any indirect, incidental, special, or consequential damages arising from your use of the App.

---

## 9. Indemnification

You agree to indemnify and hold harmless SafeTalk, its officers, directors, and employees from any claims, damages, or expenses arising from your use of the App or violation of these Terms.

---

## 10. Privacy

Your use of the App is also governed by our [Privacy Policy](privacy_policy.md). By using SafeTalk, you consent to the collection and use of information as described therein.

---

## 11. Termination

We reserve the right to suspend or terminate your account at any time, with or without notice, for violations of these Terms or any conduct that we determine to be harmful to the platform or its users.

---

## 12. Dispute Resolution

Any disputes arising from these Terms shall be resolved through **binding arbitration** under the Arbitration and Conciliation Act, 1996 (India). The seat of arbitration shall be determined at the time of filing.

---

## 13. Governing Law

These Terms are governed by the laws of **India**. Any legal proceedings shall be subject to the exclusive jurisdiction of the courts in India.

---

## 14. Changes to These Terms

We may update these Terms from time to time. Changes will be communicated through the App. Continued use of the App after changes constitutes acceptance of the revised Terms.

---

## 15. Contact Us

For questions about these Terms, contact us at:

**Email:** legal@safetalk.app
**Subject Line:** Terms of Service Inquiry

---

*This document is provided as a template. Consult with a legal professional to ensure compliance with applicable laws in your jurisdiction.*
