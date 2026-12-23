-- CreateEnum
CREATE TYPE "FluxSaspay" AS ENUM ('SOFTPAY', 'CHECKOUT');

-- CreateEnum
CREATE TYPE "StatutSaspay" AS ENUM ('EN_ATTENTE', 'SUCCESS', 'ECHEC', 'ANNULE');

-- CreateTable
CREATE TABLE "transactions_saspay" (
    "id" TEXT NOT NULL,
    "locataireId" TEXT NOT NULL,
    "loyerId" TEXT NOT NULL,
    "montant" INTEGER NOT NULL,
    "devise" TEXT NOT NULL DEFAULT 'XOF',
    "pays" TEXT NOT NULL DEFAULT 'CI',
    "reseau" TEXT,
    "flux" "FluxSaspay" NOT NULL DEFAULT 'SOFTPAY',
    "statut" "StatutSaspay" NOT NULL DEFAULT 'EN_ATTENTE',
    "cleIdempotence" TEXT NOT NULL,
    "saspayPaymentId" TEXT,
    "saspaySessionId" TEXT,
    "urlPaiement" TEXT,
    "montantDebite" TEXT,
    "montantNet" TEXT,
    "referenceSaspay" TEXT,
    "nombreRelances" INTEGER NOT NULL DEFAULT 0,
    "erreur" TEXT,
    "paiementId" TEXT,
    "livreLe" TIMESTAMP(3),
    "creeLe" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "modifieLe" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "transactions_saspay_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "transactions_saspay_cleIdempotence_key" ON "transactions_saspay"("cleIdempotence");

-- CreateIndex
CREATE UNIQUE INDEX "transactions_saspay_saspayPaymentId_key" ON "transactions_saspay"("saspayPaymentId");

-- CreateIndex
CREATE UNIQUE INDEX "transactions_saspay_saspaySessionId_key" ON "transactions_saspay"("saspaySessionId");

-- CreateIndex
CREATE UNIQUE INDEX "transactions_saspay_paiementId_key" ON "transactions_saspay"("paiementId");

-- CreateIndex
CREATE INDEX "transactions_saspay_locataireId_creeLe_idx" ON "transactions_saspay"("locataireId", "creeLe");

-- CreateIndex
CREATE INDEX "transactions_saspay_loyerId_idx" ON "transactions_saspay"("loyerId");

-- CreateIndex
CREATE INDEX "transactions_saspay_statut_idx" ON "transactions_saspay"("statut");

-- AddForeignKey
ALTER TABLE "transactions_saspay" ADD CONSTRAINT "transactions_saspay_locataireId_fkey" FOREIGN KEY ("locataireId") REFERENCES "locataires"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "transactions_saspay" ADD CONSTRAINT "transactions_saspay_loyerId_fkey" FOREIGN KEY ("loyerId") REFERENCES "loyers"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "transactions_saspay" ADD CONSTRAINT "transactions_saspay_paiementId_fkey" FOREIGN KEY ("paiementId") REFERENCES "paiements"("id") ON DELETE SET NULL ON UPDATE CASCADE;
