# PesaFlow — Mobile Money Text Extractor & Financial Manager

**PesaFlow** is a privacy-first Flutter app that extracts and tracks mobile money transactions for East African financial services (Safaricom M-Pesa, Airtel Money, KCB Bank, Equity Bank, Co-op Bank, etc.).

It reads SMS messages from the phone, filters out personal messages using a 3-layer filter, extracts structured financial details (Transaction ID, Amount, Fee, Balance, Recipient, Sender, Date, Time), and shows the financial activity in a dashboard with one-tap Excel export.

> 🔒 **Your SMS messages stay on your phone.** All parsing happens on the device with rule-based extractors, with no AI service involved. The app works fully offline without an account. If you choose to sign in, the extracted fields (amounts, names, phone numbers, balances, dates) are backed up to Supabase, but the SMS text is not.

---

## 📱 Mobile App (Flutter)

The mobile client is built natively with **Flutter** (Dart + Kotlin) and features:

* **Real Device SMS Ingestion:** Direct integration with Android's `Telephony.Sms` content provider via native Kotlin `MethodChannel`.
* **SMS Permission Controls:** Interactive permission management with an in-app toggle (**"Stop SMS Reading" ⇋ "Enable SMS Reading"**) and a direct shortcut to system Android App Details Settings.
* **3-Layer Financial Privacy Filter:**
  1. **Filter A (Approved Senders):** Matches verified financial sender names (`MPESA`, `SAFARICOM`, `AIRTEL`, `KCB`, `EQUITY`, `COOP`, `NCBA`, `ABSA`, `STANBIC`, etc.).
  2. **Filter B (Financial Keywords):** Requires action verbs (`Sent`, `Received`, `Paid`, `Withdrawn`, `Bought`, `Balance`, `Debited`, `Credited`, `Confirmed`, `Paybill`).
  3. **Filter C (Currency & Pattern Validation):** Validates currency markers (`KSh`, `KES`, `USD`) and numerical amounts. Personal texts, OTP codes, and family messages are discarded immediately.
* **Excel Export (.xlsx):** One-tap export, built on the phone so it works offline. Saves the spreadsheet directly into the phone's **Downloads** folder (`MediaStore.Downloads`) and triggers Android's "Open With" dialog (Microsoft Excel, Google Sheets, Drive).
* **Cloud Backup (optional):** Sign in with email and password to back up transactions to Supabase and restore them on another phone. Open it with the cloud icon on the Dashboard.
* **Core Tabs:**
  * **📊 Dashboard:** Total Net Flow, Total Received (Green), Total Sent (Red), transaction count, and recent transactions.
  * **📋 Transactions:** Real-time search by contact, amount, or transaction ID, with provider filter chips (`All`, `M-Pesa`, `Airtel Money`, `Bank`) and detailed bottom sheet view.
  * **🏦 Accounts:** Balances and flow breakdowns grouped by provider account.
  * **📥 SMS Scanner:** Device SMS permission controls, scan status, Excel download, and manual message parsing.

> **Platforms:** Android only for SMS reading. iOS does not let apps read SMS messages, and saving, Excel export and SMS scanning are not implemented there.

---

## 🗄️ Database (Supabase)

The app talks directly to [Supabase](https://supabase.com); there is no separate backend to run.

* **Table:** `transactions`, created by the SQL in [`supabase/migrations`](supabase/migrations).
* **Access:** Row Level Security lets each signed-in user read and change only their own rows.
* **Syncing:** Runs after sign-in, after each inbox scan, after a manual entry, and with **Sync now**. Syncing again does not create duplicates.

---

## 🚀 Getting Started

### 1. Prerequisites
* Flutter SDK with Dart 3.13.7 or newer
* An Android phone with USB debugging enabled
* A free Supabase account, only if you want cloud backup

### 2. Set Up Supabase (optional)
1. Create a project at [supabase.com/dashboard](https://supabase.com/dashboard).
2. Open **SQL Editor**, paste the contents of [`supabase/migrations/20261212000000_create_transactions.sql`](supabase/migrations/20261212000000_create_transactions.sql) and run it once.
3. Copy `mobile/supabase.example.json` to `mobile/supabase.json`, then fill in the project URL and **publishable** key from the project's API settings. Git ignores this file.

   ⚠️ Never put the **secret** (`service_role`) key in the app. It bypasses Row Level Security.
4. New accounts must confirm their email by default. Supabase's built-in email service is for testing only, so set up custom SMTP in the project's authentication settings before giving the app to other people. While developing, you can turn off email confirmation instead.

### 3. Run the App
```bash
cd mobile
flutter pub get
flutter run --dart-define-from-file=supabase.json
```
Without Supabase, use plain `flutter run`. The app then keeps everything on the phone.

### 4. Run the Tests
```bash
cd mobile
flutter test
```

---

## 📄 License

MIT
