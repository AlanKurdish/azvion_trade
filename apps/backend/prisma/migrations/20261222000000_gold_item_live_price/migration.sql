-- AlterTable
ALTER TABLE `gold_price_items` ADD COLUMN `price_mode` VARCHAR(10) NOT NULL DEFAULT 'FIXED',
    ADD COLUMN `pair` VARCHAR(10) NULL,
    ADD COLUMN `formula` VARCHAR(500) NULL;
