from pydantic import BaseModel
from typing import Optional, Dict, Any, List
from datetime import datetime

class TextIngestRequest(BaseModel):
    text: str
    source_type: Optional[str] = "mpesa"
    sender: Optional[str] = None
    custom_instruction: Optional[str] = None

class ExtractedDataResponse(BaseModel):
    id: int
    transaction_id: Optional[str] = None
    provider: Optional[str] = "M-Pesa"
    transaction_type: Optional[str] = "Other"
    amount: Optional[float] = 0.0
    fee: Optional[float] = 0.0
    balance: Optional[float] = None
    recipient: Optional[str] = None
    sender: Optional[str] = None
    phone: Optional[str] = None
    account_number: Optional[str] = None
    category: Optional[str] = "General"
    date_str: Optional[str] = None
    time_str: Optional[str] = None
    source_type: str
    raw_text: str
    extracted_json: Optional[Dict[str, Any]] = None
    created_at: datetime

    class Config:
        from_attributes = True

class BatchIngestRequest(BaseModel):
    items: List[TextIngestRequest]
    global_instruction: Optional[str] = None

class DashboardSummaryResponse(BaseModel):
    total_received: float
    total_sent: float
    transaction_count: int
    net_flow: float
    provider_breakdown: Dict[str, int]
    recent_transactions: List[ExtractedDataResponse]

class AccountSummaryResponse(BaseModel):
    provider: str
    transaction_count: int
    total_in: float
    total_out: float
    latest_balance: Optional[float] = None

class TriggerWordCreate(BaseModel):
    word: str
    category: str

class TriggerWordResponse(BaseModel):
    id: int
    word: str
    category: str
    created_at: datetime

    class Config:
        from_attributes = True
