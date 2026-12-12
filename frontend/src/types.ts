export interface ExtractedData {
    id: number;
    transaction_id?: string | null;
    provider?: string;
    transaction_type?: string;
    amount?: number;
    fee?: number;
    balance?: number | null;
    recipient?: string | null;
    sender?: string | null;
    phone?: string | null;
    account_number?: string | null;
    category?: string;
    date_str?: string | null;
    time_str?: string | null;
    source_type: string;
    raw_text: string;
    extracted_json: Record<string, any> | null;
    created_at: string;
}

export interface DashboardSummary {
    total_received: number;
    total_sent: number;
    transaction_count: number;
    net_flow: number;
    provider_breakdown: Record<string, number>;
    recent_transactions: ExtractedData[];
}

export interface AccountSummary {
    provider: string;
    transaction_count: number;
    total_in: number;
    total_out: number;
    latest_balance: number | null;
}

export interface TriggerWord {
    id: number;
    word: string;
    category: string;
    created_at: string;
}

export interface TextIngestRequest {
    text: string;
    source_type?: string;
    sender?: string;
    custom_instruction?: string;
}

export interface TriggerWordCreate {
    word: string;
    category: string;
}
