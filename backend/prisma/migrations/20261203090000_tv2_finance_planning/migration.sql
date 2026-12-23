-- AlterTable
ALTER TABLE "finance_jars" ADD COLUMN     "goal_amount_vnd" BIGINT,
ADD COLUMN     "goal_deadline" TIMESTAMPTZ(3),
ADD COLUMN     "locked" BOOLEAN NOT NULL DEFAULT false;

-- AlterTable
ALTER TABLE "finance_transactions" ADD COLUMN     "planned_id" UUID;

-- CreateTable
CREATE TABLE "finance_monthly_budgets" (
    "book_id" UUID NOT NULL,
    "month" TEXT NOT NULL,
    "amount_vnd" BIGINT NOT NULL,

    CONSTRAINT "finance_monthly_budgets_pkey" PRIMARY KEY ("book_id","month")
);

-- CreateTable
CREATE TABLE "finance_planned" (
    "id" UUID NOT NULL,
    "book_id" UUID NOT NULL,
    "jar_id" UUID,
    "title" TEXT NOT NULL,
    "amount_vnd" BIGINT NOT NULL,
    "due_at" TIMESTAMPTZ(3) NOT NULL,
    "category" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'pending',

    CONSTRAINT "finance_planned_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "finance_jar_transfers" (
    "id" UUID NOT NULL,
    "book_id" UUID NOT NULL,
    "from_id" UUID NOT NULL,
    "to_id" UUID NOT NULL,
    "amount_vnd" BIGINT NOT NULL,
    "at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "finance_jar_transfers_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "finance_planned_book_id_due_at_idx" ON "finance_planned"("book_id", "due_at");

-- CreateIndex
CREATE INDEX "finance_jar_transfers_book_id_at_idx" ON "finance_jar_transfers"("book_id", "at");

-- CreateIndex
CREATE UNIQUE INDEX "finance_transactions_planned_id_key" ON "finance_transactions"("planned_id");

-- AddForeignKey
ALTER TABLE "finance_transactions" ADD CONSTRAINT "finance_transactions_planned_id_fkey" FOREIGN KEY ("planned_id") REFERENCES "finance_planned"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "finance_monthly_budgets" ADD CONSTRAINT "finance_monthly_budgets_book_id_fkey" FOREIGN KEY ("book_id") REFERENCES "finance_books"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "finance_planned" ADD CONSTRAINT "finance_planned_book_id_fkey" FOREIGN KEY ("book_id") REFERENCES "finance_books"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "finance_planned" ADD CONSTRAINT "finance_planned_jar_id_fkey" FOREIGN KEY ("jar_id") REFERENCES "finance_jars"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "finance_jar_transfers" ADD CONSTRAINT "finance_jar_transfers_book_id_fkey" FOREIGN KEY ("book_id") REFERENCES "finance_books"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "finance_jar_transfers" ADD CONSTRAINT "finance_jar_transfers_from_id_fkey" FOREIGN KEY ("from_id") REFERENCES "finance_jars"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "finance_jar_transfers" ADD CONSTRAINT "finance_jar_transfers_to_id_fkey" FOREIGN KEY ("to_id") REFERENCES "finance_jars"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE finance_monthly_budgets ADD CONSTRAINT finance_budget_valid
    CHECK (month ~ '^[0-9]{4}-(0[1-9]|1[0-2])$' AND amount_vnd BETWEEN 1 AND 999999999999);
ALTER TABLE finance_planned ADD CONSTRAINT finance_planned_valid
    CHECK (amount_vnd BETWEEN -999999999999 AND 999999999999 AND amount_vnd <> 0
      AND status IN ('pending', 'recorded', 'cancelled'));
ALTER TABLE finance_jar_transfers ADD CONSTRAINT finance_transfer_valid
    CHECK (amount_vnd BETWEEN 1 AND 999999999999 AND from_id <> to_id);
ALTER TABLE finance_jars ADD CONSTRAINT finance_goal_valid
    CHECK ((goal_amount_vnd IS NULL AND goal_deadline IS NULL)
       OR (goal_amount_vnd IS NOT NULL AND goal_amount_vnd BETWEEN 1 AND 999999999999 AND goal_deadline IS NOT NULL));
