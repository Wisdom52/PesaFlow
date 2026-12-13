# PesaFlow — Mobile Money Text Extractor & Financial Manager

**PesaFlow** is a privacy-first Flutter app that extracts and tracks mobile money transactions for East African financial services (Safaricom M-Pesa, Airtel Money, KCB Bank, Equity Bank, Co-op Bank, etc.).

It reads SMS messages from the phone, filters out personal messages using a 3-layer filter, extracts structured financial details (Transaction ID, Amount, Fee, Balance, Recipient, Sender, Date, Time), and shows the financial activity in a dashboard with one-tap Excel export.

> 🔒 **Your SMS messages stay on your phone.** All parsing happens on the device with rule-based extractors, with no AI service involved. Everyone signs in to their own account. The extracted fields (amounts, names, phone numbers, balances, dates) are backed up to that account in Supabase, but the SMS text is not. Once signed in, the app also works offline.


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
* **Private Accounts:** Nothing is shown until you sign in with your phone number and password. Each account sees only its own transactions.
* **Cloud Backup:** Transactions are backed up to your account and restored when you sign in on another phone.
* **Your Own Categories:** Transactions start with no category. Create categories such as Rent or Food, then put a transaction in one from its details. Your choices are kept when the inbox is scanned again, and are backed up.
* **Automatic Rules:** Tell PesaFlow to put every transaction with a certain name (such as NAIVAS SUPERMARKET), phone number or account number into a category. After you pick a category, PesaFlow offers to do it automatically; rules are also listed and added under Categories → Edit. Rules only fill transactions that have no category, so they never change one you chose. M-Pesa messages show the business name and the account number you paid to, but not the paybill or till number, so use the name or account number for those. Masked numbers such as 0712***678 match a rule for the full number. Rules are kept on this phone only.
* **Core Tabs:**
  * **📊 Dashboard:** Net flow, money received and spent, fees, recent transactions, and your categories. Tap a category to see its transactions.
  * **📋 Transactions:** Grouped under date headings (Today, Yesterday, then the date), each showing that day's money in and out. Search by name, phone number, or transaction code; filter by date (today, yesterday, last 7 days, this month, last month, or any range you choose), by account (`All`, `M-Pesa`, `Airtel Money`, `Banks`) and by category. Tap a transaction for its details.
  * **🏦 Accounts:** Balance, money in and out, and fees for each mobile money or bank account.
  * **📥 SMS Scanner:** SMS reading controls and Excel export.

> **Platforms:** Android only for SMS reading. iOS does not let apps read SMS messages, and saving, Excel export and SMS scanning are not implemented there.

---

## 🗄️ Database (Supabase)

The app talks directly to [Supabase](https://supabase.com); there is no separate backend to run.

* **Table:** `transactions`, created by the SQL in [`supabase/migrations`](supabase/migrations).
* **Access:** Row Level Security lets each signed-in user read and change only their own rows.
* **Syncing:** Runs when the app opens, after each inbox scan, after a category change, and with **Sync now**. Syncing again does not create duplicates.

---

## 🔐 Accounts & Security

* **Sign up:** User name, phone number and password. After signing up, you sign in with the phone number and password. No SMS is sent, so no SMS service is needed.
* **Unverified numbers:** The app does not check that a phone number belongs to the person who registers it.
* **Passwords:** At least 12 characters. Supabase stores them hashed, never as readable text.
* **Forgotten passwords:** There is no self-service reset, because that needs SMS codes. The project owner can set a new password in the Supabase SQL Editor, after checking who is asking:
  ```sql
  update auth.users
  set encrypted_password = extensions.crypt('new password', extensions.gen_salt('bf', 10))
  where phone = '254712345678';
  ```
* **On the phone:** The session and each account's transactions are stored separately and encrypted, and are left out of Android backups.
* **Shared phones:** An SMS inbox holds one person's messages, so only the first account to scan it can read it. That account can unlink the phone on its **Account** screen. If it can no longer sign in, clear the app's data in Android settings.
* **Excel files:** Exports are ordinary, unencrypted files in Downloads. Anyone using the phone can open them.

---

## 🚀 Getting Started

### 1. Prerequisites
* Flutter SDK with Dart 3.13.7 or newer
* An Android phone with USB debugging enabled
* A free Supabase account

### 2. Set Up Supabase
1. Create a project at [supabase.com/dashboard](https://supabase.com/dashboard).
2. Open **SQL Editor** and run each file in [`supabase/migrations`](supabase/migrations) once, oldest first:
   1. [`20261212000000_create_transactions.sql`](supabase/migrations/20261212000000_create_transactions.sql)
   2. [`20261213000000_add_user_category.sql`](supabase/migrations/20261213000000_add_user_category.sql)
3. Copy `mobile/supabase.example.json` to `mobile/supabase.json`, then fill in the project URL and **publishable** key from the project's API settings. Git ignores this file.

   ⚠️ Never put the **secret** (`service_role`) key in the app. It bypasses Row Level Security.
4. In **Authentication**, set up sign-in. Menu names may differ slightly:

   | Setting | Value |
   |---|---|
   | Phone provider | On |
   | Enable phone confirmations | **Off**, so that no SMS is sent |
   | Email provider | Off, because the app does not use it |
   | Minimum password length | 12 |
   | Leaked password protection | On, if your Supabase plan includes it |

   If the Phone provider form insists on SMS provider details, enter any placeholder text. They are not used while phone confirmations are off.

### 3. Run the App
```bash
cd mobile
flutter pub get
flutter run --dart-define-from-file=supabase.json
```
The app cannot be used without these settings, because every screen needs a signed-in account.

### 4. Run the Tests
```bash
cd mobile
flutter test
```

---

## 📄 License

MIT. The bundled Inter font is under the [SIL Open Font License](mobile/assets/fonts/OFL.txt).
