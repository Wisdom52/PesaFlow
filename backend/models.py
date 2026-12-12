from sqlalchemy import Column, Integer, String, Float, Text, DateTime, JSON
from sqlalchemy.sql import func
from database import Base

class ExtractedData(Base):
    __tablename__ = "extracted_data"

    id = Column(Integer, primary_key=True, index=True)
    transaction_id = Column(String, index=True, nullable=True) # e.g., QK123456
    provider = Column(String, index=True, default="M-Pesa") # M-Pesa, Airtel Money, KCB, Equity
    transaction_type = Column(String, index=True, default="Other") # Send Money, Receive Money, Paybill, Buy Goods, Withdrawal, etc.
    amount = Column(Float, default=0.0)
    fee = Column(Float, default=0.0)
    balance = Column(Float, nullable=True)
    recipient = Column(String, nullable=True)
    sender = Column(String, nullable=True)
    phone = Column(String, nullable=True)
    account_number = Column(String, nullable=True)
    category = Column(String, index=True, default="General")
    date_str = Column(String, nullable=True)
    time_str = Column(String, nullable=True)
    source_type = Column(String, index=True, default="mpesa")
    raw_text = Column(Text)
    extracted_json = Column(JSON, nullable=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now())

# Alias for redesign clarity
Transaction = ExtractedData

class TriggerWord(Base):
    __tablename__ = "trigger_words"

    id = Column(Integer, primary_key=True, index=True)
    word = Column(String, unique=True, index=True)
    category = Column(String)
    created_at = Column(DateTime(timezone=True), server_default=func.now())
