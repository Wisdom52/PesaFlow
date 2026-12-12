"""
PesaFlow - Mobile Money Financial Message Filter & Parser Service
Extracts structured financial transaction data from SMS messages without any external LLM/Ollama dependency.
"""
import re
from typing import Dict, Any, Optional, Tuple, List
from datetime import datetime

# Filter A: Approved Sender IDs (whitelist)
APPROVED_SENDERS = {
    "MPESA", "M-PESA", "SAFARICOM", 
    "AIRTEL", "AIRTELMONEY", "AIRTEL MONEY",
    "KCB", "EQUITY", "EQUITYBANK", "COOP", "CO-OP", "NCBA", 
    "ABSA", "STANBIC", "SCB", "STANCHARTERED", "FAMILYBANK", "POSTBANK"
}

# Filter B: Financial Keywords (required to qualify as financial message)
FINANCIAL_KEYWORDS = [
    "sent", "received", "paid", "withdrawn", "withdraw", "deposit", "deposited",
    "bought", "airtime", "transaction cost", "new m-pesa balance", "balance is",
    "balance:", "debited", "credited", "confirmed", "trans id", "kplc", "paybill"
]

def clean_amount(val_str: Optional[str]) -> float:
    if not val_str:
        return 0.0
    cleaned = val_str.replace(",", "").strip()
    try:
        return float(cleaned)
    except ValueError:
        return 0.0

def filter_financial_message(text: str, sender: Optional[str] = None) -> Tuple[bool, str]:
    """
    Applies 3-layer Financial Message Filter:
    Filter A: Sender verification (if sender provided)
    Filter B: Transaction keyword check
    Filter C: Financial data pattern check (amount / currency indicator)
    """
    if not text or not text.strip():
        return False, "Empty message"

    # Filter A: Check sender if provided
    if sender:
        clean_sender = re.sub(r'[^A-Za-z0-9]', '', sender).upper()
        if not any(approved in clean_sender for approved in [re.sub(r'[^A-Za-z0-9]', '', s).upper() for s in APPROVED_SENDERS]):
            return False, f"Sender '{sender}' is not in approved financial senders list"

    lower_text = text.lower()

    # Filter B: Keywords check
    has_keyword = any(kw in lower_text for kw in FINANCIAL_KEYWORDS)
    if not has_keyword:
        return False, "Message does not contain financial transaction keywords"

    # Filter C: Transaction data check (Currency / Amount pattern)
    has_amount = bool(re.search(r'(?:Ksh|KES|UGX|TZS|\$|USD)\s*[\d,]+(?:\.\d{1,2})?', text, re.IGNORECASE))
    if not has_amount:
        return False, "Message does not contain recognized financial amount"

    return True, "Valid financial message"

def parse_mpesa(text: str) -> Dict[str, Any]:
    """
    Parses Safaricom M-Pesa transaction SMS formats.
    """
    data = {
        "provider": "M-Pesa",
        "transaction_id": None,
        "transaction_type": "Other",
        "amount": 0.0,
        "fee": 0.0,
        "balance": None,
        "recipient": None,
        "sender": None,
        "phone": None,
        "account_number": None,
        "date": None,
        "time": None,
        "category": "General",
        "raw_text": text
    }

    # Extract Transaction ID (e.g. QK12345678 Confirmed. or Ref: ...)
    id_match = re.search(r'\b([A-Z0-9]{8,12})\b(?:\s+Confirmed)?', text)
    if id_match:
        cand = id_match.group(1)
        if cand not in ["CONFIRMED", "MPESA", "SAFARICOM"]:
            data["transaction_id"] = cand

    # Extract Balance
    bal_match = re.search(r'(?:New\s+M-PESA\s+balance\s+is|balance\s+is)\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', text, re.IGNORECASE)
    if bal_match:
        data["balance"] = clean_amount(bal_match.group(1))

    # Extract Fee / Transaction Cost
    fee_match = re.search(r'Transaction\s+cost(?:[,\s]+)?(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', text, re.IGNORECASE)
    if fee_match:
        data["fee"] = clean_amount(fee_match.group(1))

    # Extract Date and Time
    dt_match = re.search(r'on\s+(\d{1,2}[\/\.-]\d{1,2}[\/\.-]\d{2,4})\s+at\s+(\d{1,2}:\d{2}(?:\s*[APap][Mm])?)', text)
    if dt_match:
        data["date"] = dt_match.group(1)
        data["time"] = dt_match.group(2).strip()

    # Case 1: Send Money
    send_match = re.search(r'(?:You\s+have\s+sent|sent)\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+to\s+(.+?)\s+on\s+(\d{1,2}[\/\.-]\d{1,2}[\/\.-]\d{2,4})', text, re.IGNORECASE)
    if send_match:
        data["transaction_type"] = "Send Money"
        data["category"] = "Transfer"
        data["amount"] = clean_amount(send_match.group(1))
        raw_target = send_match.group(2).strip()
        phone_match = re.search(r'(07\d{8}|01\d{8}|\+?254\d{9}|07[Xx]{8})$', raw_target)
        if phone_match:
            data["phone"] = phone_match.group(1)
            data["recipient"] = raw_target[:phone_match.start()].strip()
        else:
            data["recipient"] = raw_target
        return data

    # Case 2: Receive Money
    recv_match = re.search(r'(?:You\s+have\s+received|received)\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+from\s+(.+?)\s+on\s+(\d{1,2}[\/\.-]\d{1,2}[\/\.-]\d{2,4})', text, re.IGNORECASE)
    if recv_match:
        data["transaction_type"] = "Receive Money"
        data["category"] = "Income"
        data["amount"] = clean_amount(recv_match.group(1))
        raw_source = recv_match.group(2).strip()
        phone_match = re.search(r'(07\d{8}|01\d{8}|\+?254\d{9}|07[Xx]{8})$', raw_source)
        if phone_match:
            data["phone"] = phone_match.group(1)
            data["sender"] = raw_source[:phone_match.start()].strip()
        else:
            data["sender"] = raw_source
        return data

    # Case 3: Paybill
    paybill_match = re.search(r'(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+paid\s+to\s+([A-Za-z0-9\s\.\-_]+?)\s+for\s+account\s+([A-Za-z0-9\-_]+)\s+on', text, re.IGNORECASE)
    if paybill_match:
        data["transaction_type"] = "Paybill"
        data["category"] = "Bills & Utilities"
        data["amount"] = clean_amount(paybill_match.group(1))
        data["recipient"] = paybill_match.group(2).strip()
        data["account_number"] = paybill_match.group(3).strip()
        return data

    # Case 4: Buy Goods / Till
    buygoods_match = re.search(r'(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+paid\s+to\s+([A-Za-z0-9\s\.\-_]+?)\.?\s+on', text, re.IGNORECASE)
    if buygoods_match:
        data["transaction_type"] = "Buy Goods"
        data["category"] = "Shopping"
        data["amount"] = clean_amount(buygoods_match.group(1))
        data["recipient"] = buygoods_match.group(2).strip().rstrip('.')
        return data

    # Case 5: Withdraw
    withdraw_match = re.search(r'(?:Withdraw|withdrawn)\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+from\s+([A-Za-z0-9\s\-_]+?)(?:\s+on|\s+New)', text, re.IGNORECASE)
    if withdraw_match:
        data["transaction_type"] = "Withdrawal"
        data["category"] = "Cash Withdrawal"
        data["amount"] = clean_amount(withdraw_match.group(1))
        data["recipient"] = withdraw_match.group(2).strip()
        return data

    # Case 6: Airtime
    airtime_match = re.search(r'(?:bought|purchased)\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+of\s+airtime\s+on', text, re.IGNORECASE)
    if airtime_match:
        data["transaction_type"] = "Airtime"
        data["category"] = "Airtime & Data"
        data["amount"] = clean_amount(airtime_match.group(1))
        data["recipient"] = "Safaricom Airtime"
        return data

    # Fallback amount search
    amt_match = re.search(r'(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', text, re.IGNORECASE)
    if amt_match:
        data["amount"] = clean_amount(amt_match.group(1))

    return data

def parse_airtel(text: str) -> Dict[str, Any]:
    """
    Parses Airtel Money transaction SMS formats.
    """
    data = {
        "provider": "Airtel Money",
        "transaction_id": None,
        "transaction_type": "Other",
        "amount": 0.0,
        "fee": 0.0,
        "balance": None,
        "recipient": None,
        "sender": None,
        "phone": None,
        "account_number": None,
        "date": None,
        "time": None,
        "category": "General",
        "raw_text": text
    }

    id_match = re.search(r'(?:Trans ID:|Txn ID:|ID:)\s*([A-Za-z0-9\.]+)', text, re.IGNORECASE)
    if id_match:
        data["transaction_id"] = id_match.group(1).rstrip('.')

    bal_match = re.search(r'balance\s*(?:is|:)?\s*(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', text, re.IGNORECASE)
    if bal_match:
        data["balance"] = clean_amount(bal_match.group(1))

    fee_match = re.search(r'fee\s*(?:is|:)?\s*(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', text, re.IGNORECASE)
    if fee_match:
        data["fee"] = clean_amount(fee_match.group(1))

    dt_match = re.search(r'on\s+(\d{4}-\d{2}-\d{2}|\d{1,2}[\/\.-]\d{1,2}[\/\.-]\d{2,4})\s+(?:at\s+)?(\d{1,2}:\d{2}(?::\d{2})?)', text, re.IGNORECASE)
    if dt_match:
        data["date"] = dt_match.group(1)
        data["time"] = dt_match.group(2)

    if "sent" in text.lower():
        data["transaction_type"] = "Send Money"
        data["category"] = "Transfer"
        match = re.search(r'sent\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+to\s+([^\(\n\r]+?)(?:\s*\((07\d{8}|01\d{8}|\+?254\d{9})\))?\s+on', text, re.IGNORECASE)
        if match:
            data["amount"] = clean_amount(match.group(1))
            data["recipient"] = match.group(2).strip()
            if match.group(3):
                data["phone"] = match.group(3)
    elif "received" in text.lower():
        data["transaction_type"] = "Receive Money"
        data["category"] = "Income"
        match = re.search(r'received\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+from\s+([^\(\n\r]+?)(?:\s*\((07\d{8}|01\d{8}|\+?254\d{9})\))?\s+on', text, re.IGNORECASE)
        if match:
            data["amount"] = clean_amount(match.group(1))
            data["sender"] = match.group(2).strip()
            if match.group(3):
                data["phone"] = match.group(3)

    return data

def parse_bank(text: str) -> Dict[str, Any]:
    """
    Parses Bank transaction SMS formats (KCB, Equity, Co-op, etc.).
    """
    provider = "Bank"
    upper_text = text.upper()
    if "KCB" in upper_text:
        provider = "KCB"
    elif "EQUITY" in upper_text:
        provider = "Equity Bank"
    elif "COOP" in upper_text or "CO-OP" in upper_text:
        provider = "Co-op Bank"
    elif "NCBA" in upper_text:
        provider = "NCBA"

    data = {
        "provider": provider,
        "transaction_id": None,
        "transaction_type": "Other",
        "amount": 0.0,
        "fee": 0.0,
        "balance": None,
        "recipient": None,
        "sender": None,
        "phone": None,
        "account_number": None,
        "date": None,
        "time": None,
        "category": "Banking",
        "raw_text": text
    }

    # Extract account reference
    ac_match = re.search(r'A\/C\s*([xX0-9]+)', text)
    if ac_match:
        data["account_number"] = ac_match.group(1)

    # Reference
    ref_match = re.search(r'(?:Ref|Txn|Ref No)[:\s]+([A-Za-z0-9]+)', text, re.IGNORECASE)
    if ref_match:
        data["transaction_id"] = ref_match.group(1)

    # Balance
    bal_match = re.search(r'(?:Available\s+Balance|Balance)[:\s]+(?:KES|Ksh)\.?\s*([\d,]+\.?\d*)', text, re.IGNORECASE)
    if bal_match:
        data["balance"] = clean_amount(bal_match.group(1))

    # Debit / Credit
    if "debited" in text.lower():
        data["transaction_type"] = "Bank Debit"
        data["category"] = "Outgoing"
        amt_match = re.search(r'debited\s+(?:by|with)?\s*(?:KES|Ksh)\.?\s*([\d,]+\.?\d*)', text, re.IGNORECASE)
        if amt_match:
            data["amount"] = clean_amount(amt_match.group(1))
    elif "credited" in text.lower():
        data["transaction_type"] = "Bank Credit"
        data["category"] = "Income"
        amt_match = re.search(r'credited\s+(?:by|with)?\s*(?:KES|Ksh)\.?\s*([\d,]+\.?\d*)', text, re.IGNORECASE)
        if amt_match:
            data["amount"] = clean_amount(amt_match.group(1))

    return data

def extract_transaction_data(text: str, source_type: str = "mpesa", sender: Optional[str] = None) -> Dict[str, Any]:
    """
    Main extraction interface.
    Runs message through Financial Message Filter, detects provider, parses structured fields.
    Zero Ollama / external AI dependency.
    """
    # 1. Filter Message
    is_valid, reason = filter_financial_message(text, sender)
    if not is_valid:
        return {
            "status": "filtered_out",
            "reason": reason,
            "raw_text": text,
            "is_financial": False
        }

    # 2. Provider Detection
    lower_text = text.lower()
    lower_sender = (sender or "").lower()

    if "airtel" in lower_text or "airtel" in lower_sender or text.startswith("Trans ID: AM") or "Txn ID: AM" in text:
        parsed = parse_airtel(text)
    elif any(b in lower_text or b in lower_sender for b in ["kcb", "equity", "coop", "ncba", "bank"]) or "a/c" in lower_text:
        parsed = parse_bank(text)
    else:
        # Default to M-Pesa parser (covers Safaricom M-Pesa)
        parsed = parse_mpesa(text)

    parsed["status"] = "success"
    parsed["is_financial"] = True
    return parsed

# Legacy alias for backward compatibility with existing calls
def extract_data(text: str, source_type: str = "mpesa", custom_instruction: str = None, model: str = None) -> Dict[str, Any]:
    return extract_transaction_data(text, source_type)
