CREATE UNIQUE INDEX "finance_transactions_book_id_id_key"
    ON "finance_transactions" ("book_id", "id");

CREATE TABLE "finance_transaction_sources" (
    "book_id" UUID NOT NULL,
    "transaction_id" UUID NOT NULL,
    "source_type" TEXT NOT NULL CHECK ("source_type" IN ('receipt', 'bank')),
    "source_key" TEXT NOT NULL,
    "document_day" TEXT,
    "time_known" BOOLEAN NOT NULL DEFAULT false,
    CONSTRAINT "finance_transaction_sources_pkey"
        PRIMARY KEY ("book_id", "source_type", "source_key"),
    CONSTRAINT "finance_transaction_sources_book_id_transaction_id_fkey"
        FOREIGN KEY ("book_id", "transaction_id")
        REFERENCES "finance_transactions" ("book_id", "id")
        ON DELETE RESTRICT ON UPDATE CASCADE
);

CREATE INDEX "finance_transaction_sources_book_id_transaction_id_idx"
    ON "finance_transaction_sources" ("book_id", "transaction_id");
CREATE INDEX "finance_transaction_sources_book_id_document_day_idx"
    ON "finance_transaction_sources" ("book_id", "document_day");
