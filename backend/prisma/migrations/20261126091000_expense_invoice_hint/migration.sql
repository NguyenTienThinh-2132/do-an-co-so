ALTER TABLE "finance_transaction_sources" ADD COLUMN "invoice_hint" TEXT;
CREATE INDEX "finance_transaction_sources_book_id_invoice_hint_idx"
    ON "finance_transaction_sources" ("book_id", "invoice_hint");
