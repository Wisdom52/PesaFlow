# PesaFlow — Mobile Money Text Extractor & Financial Manager

**PesaFlow** is an offline-capable, privacy-first mobile money transaction extractor and financial analytics system designed for East African mobile financial services (Safaricom M-Pesa, Airtel Money, KCB Bank, Equity Bank, Co-op Bank, etc.).

It automatically reads incoming SMS messages from the device, filters out personal messages using a 3-layer security filter, extracts structured financial details (Transaction ID, Amount, Fee, Balance, Recipient, Sender, Date, Time), and visualizes the financial activity across dedicated mobile and web dashboards with one-tap Excel export.

> 🔒 **100% Local & Deterministic:** No Ollama or external LLM dependencies. All parsing is handled instantly on-device using local regex and rule-based extractors, guaranteeing zero data leakage and full offline capability.

---

## 📱 Mobile App (Flutter)

The mobile client is built natively with **Flutter** (Dart + Kotlin) and features:

* **Real Device SMS Ingestion:** Direct integration with Android's `Telephony.Sms` content provider via native Kotlin `MethodChannel`.
* **SMS Permission Controls:** Interactive permission management with an in-app toggle (**"Stop SMS Reading" ⇋ "Enable SMS Reading"**) and a direct shortcut to system Android App Details Settings.
* **3-Layer Financial Privacy Filter:**
  1. **Filter A (Approved Senders):** Matches verified financial sender names (`MPESA`, `SAFARICOM`, `AIRTEL`, `KCB`, `EQUITY`, `COOP`, `NCBA`, `ABSA`, `STANBIC`, etc.).
  2. **Filter B (Financial Keywords):** Requires action verbs (`Sent`, `Received`, `Paid`, `Withdrawn`, `Bought`, `Balance`, `Debited`, `Credited`, `Confirmed`, `Paybill`).
  3. **Filter C (Currency & Pattern Validation):** Validates currency markers (`KSh`, `KES`, `USD`) and numerical amounts. Personal texts, OTP codes, and family messages are discarded immediately.
* **Excel Export (.xlsx / .csv):** One-tap export that saves the spreadsheet directly into the phone's **Downloads** folder (`MediaStore.Downloads`) and triggers Android's "Open With" dialog (Microsoft Excel, Google Sheets, Drive).
* **Core Tabs:**
  * **📊 Dashboard:** Total Net Flow, Total Received (Green), Total Sent (Red), transaction count, and recent transactions.
  * **📋 Transactions:** Real-time search by contact, amount, or transaction ID, with provider filter chips (`All`, `M-Pesa`, `Airtel Money`, `Bank`) and detailed bottom sheet view.
  * **🏦 Accounts:** Balances and flow breakdowns grouped by provider account.
  * **📥 SMS Scanner:** Device SMS permission controls, scan status, Excel download, and manual message parsing.

---

## 💻 Web Frontend (React + Vite + TypeScript)

* Responsive desktop & tablet dashboard built with React 18, Vite, and modern CSS.
* Accessible from any device on your local network (`http://<PC-IP>:5173`).
* Interactive transaction table, search, provider filters, batch ingestion, and multi-format exports (CSV, Excel, Word, PDF).

---

## ⚙️ Backend API (FastAPI)

* **Framework:** FastAPI with Python 3.8+
* **Database:** SQLAlchemy supporting PostgreSQL (Docker) with automatic fallback to local SQLite (`pesaflow.db`) for effortless zero-config development.
* **Extraction Service:** `parser_service.py` with multi-provider regex parsing for Safaricom M-Pesa, Airtel Money, and major banks.
* **Report Generation:** Generates real `.xlsx` (OpenPyXL), `.docx` (python-docx), `.pdf` (ReportLab), and `.csv` reports.

---

## 🚀 Getting Started

### 1. Prerequisites
* Python 3.8+
* Node.js 18+
* Flutter SDK (3.40+)
* Android Device with USB Debugging enabled (for mobile deployment)

---

### 2. Backend Setup
```bash
cd backend
pip install -r requirements.txt
python run.py
```
*API will run on `http://0.0.0.0:8000` (auto-creates database tables and listens across local network).*

---

### 3. Web Frontend Setup
```bash
cd frontend
npm install
npm run dev
```
*Web dashboard opens at `http://localhost:5173` (or `http://<your-ip>:5173` on mobile browsers).*

---

### 4. Running the Flutter Mobile App on Device
1. Connect your Android phone via USB cable and ensure **USB Debugging** is enabled.
2. In the `mobile` folder:
```bash
cd mobile
flutter run
```
3. The app compiles and installs directly onto your phone screen.

---

## 🔌 Core API Endpoints

| Endpoint | Method | Description |
|---|---|---|
| `/dashboard/summary` | `GET` | Financial summary (total received, sent, net flow, counts) |
| `/transactions` | `GET` | Search and filter transactions (by provider, type, date) |
| `/accounts` | `GET` | Balances and cash flows grouped by account/provider |
| `/ingest` | `POST` | Ingest and parse a single SMS message |
| `/ingest/batch` | `POST` | Ingest and parse a batch list of SMS messages |
| `/filter` | `POST` | Test text against the 3-layer financial filter without saving |
| `/export/excel` | `GET, HEAD` | Download formatted transactions Excel file (`.xlsx`) |
| `/export/csv` | `GET, HEAD` | Download CSV spreadsheet |
| `/export/pdf` | `GET, HEAD` | Download printable PDF financial report |
| `/export/word` | `GET, HEAD` | Download formatted Word document (`.docx`) |

---

## 📄 License

MIT
