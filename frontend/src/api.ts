import type { ExtractedData, TriggerWord, TextIngestRequest, TriggerWordCreate, DashboardSummary, AccountSummary } from './types';

const API_BASE_URL = typeof window !== 'undefined' && window.location.hostname !== 'localhost'
    ? `http://${window.location.hostname}:8000`
    : 'http://localhost:8000';

export const api = {
    // Text ingestion (offline/rule-based parser)
    ingestText: async (data: TextIngestRequest): Promise<ExtractedData> => {
        const response = await fetch(`${API_BASE_URL}/ingest`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(data),
        });
        if (!response.ok) throw new Error('Failed to ingest text');
        return response.json();
    },

    ingestBatch: async (items: TextIngestRequest[], global_instruction?: string): Promise<ExtractedData[]> => {
        const response = await fetch(`${API_BASE_URL}/ingest/batch`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ items, global_instruction }),
        });
        if (!response.ok) throw new Error('Failed to ingest batch');
        return response.json();
    },

    // Dashboard summary
    getDashboardSummary: async (): Promise<DashboardSummary> => {
        const response = await fetch(`${API_BASE_URL}/dashboard/summary`);
        if (!response.ok) throw new Error('Failed to fetch dashboard summary');
        return response.json();
    },

    // Get all transactions
    getTransactions: async (params?: { search?: string; provider?: string; transaction_type?: string }): Promise<ExtractedData[]> => {
        const query = new URLSearchParams();
        if (params?.search) query.append('search', params.search);
        if (params?.provider) query.append('provider', params.provider);
        if (params?.transaction_type) query.append('transaction_type', params.transaction_type);
        
        const response = await fetch(`${API_BASE_URL}/transactions?${query.toString()}`);
        if (!response.ok) throw new Error('Failed to fetch transactions');
        return response.json();
    },

    // Legacy alias
    getData: async (): Promise<ExtractedData[]> => {
        const response = await fetch(`${API_BASE_URL}/data`);
        if (!response.ok) throw new Error('Failed to fetch data');
        return response.json();
    },

    // Accounts summary
    getAccounts: async (): Promise<AccountSummary[]> => {
        const response = await fetch(`${API_BASE_URL}/accounts`);
        if (!response.ok) throw new Error('Failed to fetch accounts');
        return response.json();
    },

    // Export endpoints
    exportCSV: async (): Promise<void> => {
        window.open(`${API_BASE_URL}/export/csv`, '_blank');
    },

    exportExcel: async (): Promise<void> => {
        window.open(`${API_BASE_URL}/export/excel`, '_blank');
    },

    exportPDF: async (): Promise<void> => {
        window.open(`${API_BASE_URL}/export/pdf`, '_blank');
    },

    exportWord: async (): Promise<void> => {
        window.open(`${API_BASE_URL}/export/word`, '_blank');
    },

    // Trigger words
    getTriggerWords: async (): Promise<TriggerWord[]> => {
        const response = await fetch(`${API_BASE_URL}/trigger-words`);
        if (!response.ok) throw new Error('Failed to fetch trigger words');
        return response.json();
    },

    createTriggerWord: async (data: TriggerWordCreate): Promise<TriggerWord> => {
        const response = await fetch(`${API_BASE_URL}/trigger-words`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(data),
        });
        if (!response.ok) throw new Error('Failed to create trigger word');
        return response.json();
    },

    deleteTriggerWord: async (id: number): Promise<void> => {
        const response = await fetch(`${API_BASE_URL}/trigger-words/${id}`, {
            method: 'DELETE',
        });
        if (!response.ok) throw new Error('Failed to delete trigger word');
    },
};
