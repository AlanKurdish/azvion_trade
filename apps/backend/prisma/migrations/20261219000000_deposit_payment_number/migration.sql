-- AlterTable
ALTER TABLE `wallet_requests` ADD COLUMN `payment_number` VARCHAR(50) NULL;

-- CreateIndex
CREATE INDEX `wallet_requests_payment_number_idx` ON `wallet_requests`(`payment_number`);
