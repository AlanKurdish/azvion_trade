import {
  Body,
  Controller,
  Get,
  HttpCode,
  Param,
  ParseUUIDPipe,
  Post,
  Put,
  Query,
  StreamableFile,
  UploadedFile,
  UseGuards,
  UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { Throttle } from '@nestjs/throttler';
import { memoryStorage } from 'multer';
import { Role } from '@prisma/client';
import { JwtAuthGuard } from '../common/guards/jwt-auth.guard';
import { RolesGuard } from '../common/guards/roles.guard';
import { ClientThrottlerGuard } from '../common/guards/client-throttler.guard';
import { Roles } from '../common/decorators/roles.decorator';
import { CurrentUser } from '../common/decorators/current-user.decorator';
import { WalletService } from './wallet.service';
import {
  AdminListQueryDto,
  AdminSetStatusDto,
  CreateDepositDto,
  CreateWithdrawalDto,
  FibSettingsDto,
  PageQueryDto,
} from './dto/wallet.dto';

const RECEIPT_MAX_BYTES = 8 * 1024 * 1024;

/**
 * Deposits by FIB transfer and withdrawals, both checked by an admin.
 * Errors carry a `code`: receipt_required, receipt_invalid, too_many_pending,
 * insufficient_balance (balance, needed), not_pending, stale, not_found,
 * deposits_closed, withdrawals_closed.
 */
@Controller('wallet')
@UseGuards(JwtAuthGuard)
export class WalletController {
  constructor(private readonly wallet: WalletService) {}

  @Get()
  overview(@CurrentUser('id') userId: string) {
    return this.wallet.overview(userId);
  }

  @Get('requests')
  listMine(@CurrentUser('id') userId: string, @Query() q: PageQueryDto) {
    return this.wallet.listMine(userId, q.page, q.limit);
  }

  /** multipart/form-data: amount, paymentNumber, note?, receipt (image file). */
  @Post('deposits')
  @UseGuards(ClientThrottlerGuard)
  @Throttle({ short: { limit: 5, ttl: 60_000 }, long: { limit: 20, ttl: 600_000 } })
  @UseInterceptors(
    FileInterceptor('receipt', {
      storage: memoryStorage(),
      limits: { fileSize: RECEIPT_MAX_BYTES, files: 1, fields: 5 },
    }),
  )
  createDeposit(
    @CurrentUser('id') userId: string,
    @Body() dto: CreateDepositDto,
    @UploadedFile() receipt?: { buffer: Buffer },
  ) {
    return this.wallet.createDeposit(userId, dto, receipt);
  }

  @Post('withdrawals')
  @UseGuards(ClientThrottlerGuard)
  @Throttle({ short: { limit: 5, ttl: 60_000 }, long: { limit: 20, ttl: 600_000 } })
  createWithdrawal(@CurrentUser('id') userId: string, @Body() dto: CreateWithdrawalDto) {
    return this.wallet.createWithdrawal(userId, dto);
  }

  @Post('requests/:id/cancel')
  @HttpCode(200)
  cancel(@CurrentUser('id') userId: string, @Param('id', ParseUUIDPipe) id: string) {
    return this.wallet.cancelMine(userId, id);
  }

  /** The receipt picture, for the request's owner or an admin. */
  @Get('requests/:id/receipt')
  async receipt(
    @CurrentUser() user: { id: string; role: string },
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    const file = await this.wallet.receipt(id, user);
    return new StreamableFile(file.stream, {
      type: file.mime,
      disposition: 'inline',
    });
  }

  // ── Admin ─────────────────────────────────────────────────

  @Get('admin/requests')
  @UseGuards(RolesGuard)
  @Roles(Role.ADMIN)
  adminList(@Query() q: AdminListQueryDto) {
    return this.wallet.adminList(q);
  }

  @Get('admin/summary')
  @UseGuards(RolesGuard)
  @Roles(Role.ADMIN)
  adminSummary() {
    return this.wallet.adminSummary();
  }

  @Get('admin/settings')
  @UseGuards(RolesGuard)
  @Roles(Role.ADMIN)
  adminSettings() {
    return this.wallet.adminSettings();
  }

  @Put('admin/settings')
  @UseGuards(RolesGuard)
  @Roles(Role.ADMIN)
  updateSettings(@Body() dto: FibSettingsDto) {
    return this.wallet.updateSettings(dto);
  }

  @Get('admin/requests/:id')
  @UseGuards(RolesGuard)
  @Roles(Role.ADMIN)
  adminGet(@Param('id', ParseUUIDPipe) id: string) {
    return this.wallet.adminGet(id);
  }

  /** Approve, decline or put back to pending; optionally with a new amount and a note for the user. */
  @Post('admin/requests/:id/status')
  @HttpCode(200)
  @UseGuards(RolesGuard)
  @Roles(Role.ADMIN)
  adminSetStatus(
    @CurrentUser('id') adminId: string,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: AdminSetStatusDto,
  ) {
    return this.wallet.adminSetStatus(adminId, id, dto);
  }
}
