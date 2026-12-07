-- AlterTable
ALTER TABLE `transactions` ADD COLUMN `wallet_request_id` VARCHAR(191) NULL;

-- CreateTable
CREATE TABLE `wallet_requests` (
    `id` VARCHAR(191) NOT NULL,
    `user_id` VARCHAR(191) NOT NULL,
    `type` ENUM('DEPOSIT', 'WITHDRAWAL') NOT NULL,
    `status` ENUM('PENDING', 'APPROVED', 'DECLINED', 'CANCELLED') NOT NULL DEFAULT 'PENDING',
    `requested_amount` DECIMAL(18, 2) NOT NULL,
    `amount` DECIMAL(18, 2) NOT NULL,
    `applied_amount` DECIMAL(18, 2) NOT NULL DEFAULT 0,
    `receipt_file` VARCHAR(100) NULL,
    `payout_account` VARCHAR(50) NULL,
    `payout_name` VARCHAR(100) NULL,
    `user_note` VARCHAR(500) NULL,
    `admin_note` VARCHAR(500) NULL,
    `reviewed_by_id` VARCHAR(191) NULL,
    `reviewed_at` DATETIME(3) NULL,
    `version` INTEGER NOT NULL DEFAULT 0,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `updated_at` DATETIME(3) NOT NULL,

    INDEX `wallet_requests_user_id_created_at_idx`(`user_id`, `created_at`),
    INDEX `wallet_requests_type_status_created_at_idx`(`type`, `status`, `created_at`),
    PRIMARY KEY (`id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `wallet_request_logs` (
    `id` VARCHAR(191) NOT NULL,
    `request_id` VARCHAR(191) NOT NULL,
    `actor_id` VARCHAR(191) NULL,
    `actor_role` VARCHAR(10) NOT NULL,
    `from_status` ENUM('PENDING', 'APPROVED', 'DECLINED', 'CANCELLED') NULL,
    `to_status` ENUM('PENDING', 'APPROVED', 'DECLINED', 'CANCELLED') NOT NULL,
    `amount` DECIMAL(18, 2) NOT NULL,
    `balance_delta` DECIMAL(18, 2) NOT NULL,
    `note` VARCHAR(500) NULL,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

    INDEX `wallet_request_logs_request_id_idx`(`request_id`),
    PRIMARY KEY (`id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `gold_price_groups` (
    `id` VARCHAR(191) NOT NULL,
    `name_en` VARCHAR(100) NOT NULL,
    `name_ar` VARCHAR(100) NULL,
    `name_ckb` VARCHAR(100) NULL,
    `unit` VARCHAR(10) NOT NULL DEFAULT 'MITHQAL',
    `order` INTEGER NOT NULL DEFAULT 0,
    `is_active` BOOLEAN NOT NULL DEFAULT true,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `updated_at` DATETIME(3) NOT NULL,

    PRIMARY KEY (`id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateTable
CREATE TABLE `gold_price_items` (
    `id` VARCHAR(191) NOT NULL,
    `group_id` VARCHAR(191) NOT NULL,
    `name_en` VARCHAR(100) NOT NULL,
    `name_ar` VARCHAR(100) NULL,
    `name_ckb` VARCHAR(100) NULL,
    `price` DECIMAL(18, 2) NOT NULL,
    `order` INTEGER NOT NULL DEFAULT 0,
    `is_active` BOOLEAN NOT NULL DEFAULT true,
    `created_at` DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    `updated_at` DATETIME(3) NOT NULL,

    INDEX `gold_price_items_group_id_idx`(`group_id`),
    PRIMARY KEY (`id`)
) DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- CreateIndex
CREATE INDEX `transactions_wallet_request_id_idx` ON `transactions`(`wallet_request_id`);

-- AddForeignKey
ALTER TABLE `wallet_requests` ADD CONSTRAINT `wallet_requests_user_id_fkey` FOREIGN KEY (`user_id`) REFERENCES `users`(`id`) ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `wallet_request_logs` ADD CONSTRAINT `wallet_request_logs_request_id_fkey` FOREIGN KEY (`request_id`) REFERENCES `wallet_requests`(`id`) ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE `gold_price_items` ADD CONSTRAINT `gold_price_items_group_id_fkey` FOREIGN KEY (`group_id`) REFERENCES `gold_price_groups`(`id`) ON DELETE CASCADE ON UPDATE CASCADE;
