from fastapi import FastAPI, Depends, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse
from sqlalchemy.orm import Session
from sqlalchemy import or_, and_, desc
from typing import List, Optional
import pandas as pd
import io
from datetime import datetime

import models
import database
import schemas
from database import engine, get_db
from parser_service import extract_transaction_data, filter_financial_message

# Create database tables
models.Base.metadata.create_all(bind=engine)

app = FastAPI(
    title="PesaFlow API - Mobile Money Financial Text Extractor",
    description="Privacy-first, offline-capable mobile money transaction extractor without external LLMs."
)

origins = [
    "http://localhost:5173",
    "http://localhost:5174",
    "http://localhost:5175",
    "http://localhost:3000",
    "*"
]

app.add_middleware(
    CORSMiddleware,
    allow_origins=origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.get("/")
def read_root():
    return {
        "app": "PesaFlow API",
        "description": "Mobile Money Text Extractor & Financial Manager",
        "status": "running",
        "llm_dependency": "none (local deterministic regex & rule parser)"
    }

def create_db_transaction(text: str, source_type: str = "mpesa", sender: Optional[str] = None) -> models.ExtractedData:
    """Helper to parse and build ExtractedData model instance."""
    extracted = extract_transaction_data(text=text, source_type=source_type, sender=sender)
    
    # Even if filtered, we can store details or skip depending on rule
    return models.ExtractedData(
        transaction_id=extracted.get("transaction_id"),
        provider=extracted.get("provider", "M-Pesa"),
        transaction_type=extracted.get("transaction_type", "Other"),
        amount=extracted.get("amount", 0.0),
        fee=extracted.get("fee", 0.0),
        balance=extracted.get("balance"),
        recipient=extracted.get("recipient"),
        sender=extracted.get("sender"),
        phone=extracted.get("phone"),
        account_number=extracted.get("account_number"),
        category=extracted.get("category", "General"),
        date_str=extracted.get("date"),
        time_str=extracted.get("time"),
        source_type=extracted.get("provider", source_type).lower().replace(" ", ""),
        raw_text=text,
        extracted_json=extracted
    )

@app.post("/ingest", response_model=schemas.ExtractedDataResponse)
def ingest_text(request: schemas.TextIngestRequest, db: Session = Depends(get_db)):
    db_item = create_db_transaction(
        text=request.text,
        source_type=request.source_type or "mpesa",
        sender=request.sender
    )
    db.add(db_item)
    db.commit()
    db.refresh(db_item)
    return db_item

@app.post("/ingest/batch", response_model=List[schemas.ExtractedDataResponse])
def ingest_text_batch(batch: schemas.BatchIngestRequest, db: Session = Depends(get_db)):
    results = []
    triggers = db.query(models.TriggerWord).all()
    
    for item in batch.items:
        db_item = create_db_transaction(
            text=item.text,
            source_type=item.source_type or "mpesa",
            sender=item.sender
        )
        db.add(db_item)
        db.commit()
        db.refresh(db_item)
        
        # Check triggers
        for trigger in triggers:
            if trigger.word.lower() in item.text.lower():
                print(f"Trigger found: {trigger.word} in item {db_item.id}")
                
        results.append(db_item)
        
    return results

@app.post("/filter")
def test_financial_filter(request: schemas.TextIngestRequest):
    """Checks if a message meets financial filter rules without saving it."""
    is_valid, reason = filter_financial_message(request.text, request.sender)
    return {
        "is_financial": is_valid,
        "reason": reason,
        "preview": extract_transaction_data(request.text, sender=request.sender) if is_valid else None
    }

# 1. Dashboard Endpoint (Tab 1 from redesign)
@app.get("/dashboard/summary", response_model=schemas.DashboardSummaryResponse)
def get_dashboard_summary(db: Session = Depends(get_db)):
    all_txs = db.query(models.ExtractedData).order_by(desc(models.ExtractedData.created_at)).all()
    
    total_received = 0.0
    total_sent = 0.0
    provider_counts: dict = {}
    
    for tx in all_txs:
        prov = tx.provider or "M-Pesa"
        provider_counts[prov] = provider_counts.get(prov, 0) + 1
        
        amt = tx.amount or 0.0
        ttype = (tx.transaction_type or "").lower()
        cat = (tx.category or "").lower()
        
        if "receive" in ttype or "credit" in ttype or cat == "income":
            total_received += amt
        elif any(k in ttype for k in ["send", "paybill", "buy goods", "withdraw", "airtime", "debit"]):
            total_sent += amt + (tx.fee or 0.0)
            
    recent = all_txs[:10]
    
    return schemas.DashboardSummaryResponse(
        total_received=round(total_received, 2),
        total_sent=round(total_sent, 2),
        transaction_count=len(all_txs),
        net_flow=round(total_received - total_sent, 2),
        provider_breakdown=provider_counts,
        recent_transactions=recent
    )

# 2. Transactions Query & Filtering Endpoint (Tab 2 from redesign)
@app.get("/transactions", response_model=List[schemas.ExtractedDataResponse])
def get_transactions(
    search: Optional[str] = None,
    provider: Optional[str] = None,
    transaction_type: Optional[str] = None,
    skip: int = 0,
    limit: int = 100,
    db: Session = Depends(get_db)
):
    query = db.query(models.ExtractedData)
    
    if search:
        search_fmt = f"%{search}%"
        query = query.filter(
            or_(
                models.ExtractedData.recipient.ilike(search_fmt),
                models.ExtractedData.sender.ilike(search_fmt),
                models.ExtractedData.transaction_id.ilike(search_fmt),
                models.ExtractedData.raw_text.ilike(search_fmt)
            )
        )
        
    if provider and provider.lower() != "all":
        query = query.filter(models.ExtractedData.provider.ilike(f"%{provider}%"))
        
    if transaction_type and transaction_type.lower() != "all":
        query = query.filter(models.ExtractedData.transaction_type.ilike(f"%{transaction_type}%"))
        
    return query.order_by(desc(models.ExtractedData.created_at)).offset(skip).limit(limit).all()

# Legacy alias for /data
@app.get("/data", response_model=List[schemas.ExtractedDataResponse])
def get_data(skip: int = 0, limit: int = 100, db: Session = Depends(get_db)):
    return db.query(models.ExtractedData).order_by(desc(models.ExtractedData.created_at)).offset(skip).limit(limit).all()

# 3. Accounts Summary Endpoint (Tab 3 from redesign)
@app.get("/accounts", response_model=List[schemas.AccountSummaryResponse])
def get_accounts_summary(db: Session = Depends(get_db)):
    all_txs = db.query(models.ExtractedData).order_by(desc(models.ExtractedData.created_at)).all()
    accounts: dict = {}
    
    for tx in all_txs:
        prov = tx.provider or "M-Pesa"
        if prov not in accounts:
            accounts[prov] = {
                "provider": prov,
                "transaction_count": 0,
                "total_in": 0.0,
                "total_out": 0.0,
                "latest_balance": None
            }
        acc = accounts[prov]
        acc["transaction_count"] += 1
        
        if acc["latest_balance"] is None and tx.balance is not None:
            acc["latest_balance"] = tx.balance
            
        amt = tx.amount or 0.0
        ttype = (tx.transaction_type or "").lower()
        if "receive" in ttype or "credit" in ttype:
            acc["total_in"] += amt
        else:
            acc["total_out"] += amt + (tx.fee or 0.0)
            
    return [
        schemas.AccountSummaryResponse(
            provider=acc["provider"],
            transaction_count=acc["transaction_count"],
            total_in=round(acc["total_in"], 2),
            total_out=round(acc["total_out"], 2),
            latest_balance=acc["latest_balance"]
        )
        for acc in accounts.values()
    ]

# 4. Reports & Exports (Tab 7 from redesign)
@app.api_route("/export/csv", methods=["GET", "HEAD"])
def export_csv(db: Session = Depends(get_db)):
    data = db.query(models.ExtractedData).order_by(desc(models.ExtractedData.created_at)).all()
    
    records = []
    for item in data:
        record = {
            "ID": item.id,
            "Transaction ID": item.transaction_id or "",
            "Provider": item.provider or "",
            "Type": item.transaction_type or "",
            "Amount (KSh)": item.amount,
            "Fee (KSh)": item.fee,
            "Balance (KSh)": item.balance or "",
            "Recipient": item.recipient or "",
            "Sender": item.sender or "",
            "Phone": item.phone or "",
            "Account / Ref": item.account_number or "",
            "Category": item.category or "",
            "Date": item.date_str or (item.created_at.strftime("%Y-%m-%d") if item.created_at else ""),
            "Time": item.time_str or "",
            "Raw SMS": item.raw_text
        }
        records.append(record)
    
    df = pd.DataFrame(records)
    stream = io.StringIO()
    df.to_csv(stream, index=False)
    
    response = StreamingResponse(iter([stream.getvalue()]), media_type="text/csv")
    response.headers["Content-Disposition"] = "attachment; filename=pesaflow_transactions.csv"
    return response

@app.api_route("/export/excel", methods=["GET", "HEAD"])
def export_excel(db: Session = Depends(get_db)):
    data = db.query(models.ExtractedData).order_by(desc(models.ExtractedData.created_at)).all()
    
    records = []
    for item in data:
        records.append({
            "ID": item.id,
            "Transaction ID": item.transaction_id or "",
            "Provider": item.provider or "",
            "Type": item.transaction_type or "",
            "Amount (KSh)": item.amount,
            "Fee (KSh)": item.fee,
            "Balance (KSh)": item.balance or "",
            "Recipient": item.recipient or "",
            "Sender": item.sender or "",
            "Phone": item.phone or "",
            "Account / Ref": item.account_number or "",
            "Category": item.category or "",
            "Date": item.date_str or (item.created_at.strftime("%Y-%m-%d") if item.created_at else ""),
            "Time": item.time_str or "",
            "Raw SMS": item.raw_text
        })
    
    df = pd.DataFrame(records)
    stream = io.BytesIO()
    with pd.ExcelWriter(stream, engine='openpyxl') as writer:
        df.to_excel(writer, index=False, sheet_name="Transactions")
    
    stream.seek(0)
    response = StreamingResponse(stream, media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
    response.headers["Content-Disposition"] = "attachment; filename=pesaflow_transactions.xlsx"
    return response

@app.get("/export/word")
def export_word(db: Session = Depends(get_db)):
    from docx import Document
    
    data = db.query(models.ExtractedData).order_by(desc(models.ExtractedData.created_at)).all()
    document = Document()
    document.add_heading('PesaFlow - Extracted Financial Transactions Report', 0)
    
    for item in data:
        document.add_heading(f'{item.provider} - {item.transaction_type} #{item.transaction_id or item.id}', level=1)
        document.add_paragraph(f"Amount: KSh {item.amount:,.2f} | Fee: KSh {item.fee:,.2f} | Balance: {f'KSh {item.balance:,.2f}' if item.balance else 'N/A'}")
        if item.recipient:
            document.add_paragraph(f"Recipient: {item.recipient} {f'({item.phone})' if item.phone else ''}")
        if item.sender:
            document.add_paragraph(f"Sender: {item.sender} {f'({item.phone})' if item.phone else ''}")
        document.add_paragraph(f"Date: {item.date_str or ''} {item.time_str or ''}")
        document.add_paragraph("Raw SMS:", style='Intense Quote')
        document.add_paragraph(item.raw_text)
        
    stream = io.BytesIO()
    document.save(stream)
    stream.seek(0)
    
    response = StreamingResponse(stream, media_type="application/vnd.openxmlformats-officedocument.wordprocessingml.document")
    response.headers["Content-Disposition"] = "attachment; filename=pesaflow_transactions.docx"
    return response

@app.get("/export/pdf")
def export_pdf(db: Session = Depends(get_db)):
    from reportlab.lib.pagesizes import letter
    from reportlab.pdfgen import canvas
    from reportlab.lib import colors
    
    data = db.query(models.ExtractedData).order_by(desc(models.ExtractedData.created_at)).all()
    stream = io.BytesIO()
    c = canvas.Canvas(stream, pagesize=letter)
    width, height = letter
    y = height - 50
    
    c.setFont("Helvetica-Bold", 16)
    c.drawString(50, y, "PesaFlow - Extracted Financial Transactions")
    y -= 30
    
    for item in data:
        if y < 100:
            c.showPage()
            y = height - 50
            
        c.setFont("Helvetica-Bold", 11)
        c.drawString(50, y, f"{item.provider} | {item.transaction_type} | Ref: {item.transaction_id or item.id}")
        y -= 15
        
        c.setFont("Helvetica", 9)
        c.drawString(50, y, f"Amount: KSh {item.amount:,.2f} | Fee: KSh {item.fee:,.2f} | Category: {item.category} | Date: {item.date_str or ''}")
        y -= 13
        
        if item.recipient or item.sender:
            party = f"Recipient: {item.recipient}" if item.recipient else f"Sender: {item.sender}"
            c.drawString(50, y, f"{party} {f'({item.phone})' if item.phone else ''}")
            y -= 13
            
        c.setFillColor(colors.darkgrey)
        c.drawString(50, y, f"SMS: {item.raw_text[:90]}...")
        c.setFillColor(colors.black)
        y -= 15
        
        c.line(50, y, width-50, y)
        y -= 15
        
    c.save()
    stream.seek(0)
    
    response = StreamingResponse(stream, media_type="application/pdf")
    response.headers["Content-Disposition"] = "attachment; filename=pesaflow_transactions.pdf"
    return response

# Trigger Words endpoints
@app.post("/trigger-words", response_model=schemas.TriggerWordResponse)
def create_trigger_word(trigger: schemas.TriggerWordCreate, db: Session = Depends(get_db)):
    db_trigger = models.TriggerWord(word=trigger.word, category=trigger.category)
    db.add(db_trigger)
    db.commit()
    db.refresh(db_trigger)
    return db_trigger

@app.get("/trigger-words", response_model=List[schemas.TriggerWordResponse])
def get_trigger_words(db: Session = Depends(get_db)):
    return db.query(models.TriggerWord).all()

@app.delete("/trigger-words/{trigger_id}")
def delete_trigger_word(trigger_id: int, db: Session = Depends(get_db)):
    trigger = db.query(models.TriggerWord).filter(models.TriggerWord.id == trigger_id).first()
    if not trigger:
        raise HTTPException(status_code=404, detail="Trigger word not found")
    db.delete(trigger)
    db.commit()
    return {"message": "Trigger word deleted"}
