import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  ParseUUIDPipe,
  Patch,
  Post,
  Put,
  UploadedFile,
  UseGuards,
  UseInterceptors,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { memoryStorage } from 'multer';
import { Role } from '@prisma/client';
import { JwtAuthGuard } from '../common/guards/jwt-auth.guard';
import { RolesGuard } from '../common/guards/roles.guard';
import { Roles } from '../common/decorators/roles.decorator';
import { GoldPricesService } from './gold-prices.service';
import {
  CreateGroupDto,
  CreateItemDto,
  GoldPageDto,
  OrderDto,
  PricesDto,
  UpdateGroupDto,
  UpdateItemDto,
} from './dto/gold-prices.dto';

@Controller('gold-prices')
export class GoldPricesController {
  constructor(private readonly gold: GoldPricesService) {}

  /** Public: the picture, the currency and the active groups of prices. */
  @Get()
  publicView() {
    return this.gold.publicView();
  }

  @Get('admin')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  adminView() {
    return this.gold.adminView();
  }

  @Put('page')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  updatePage(@Body() dto: GoldPageDto) {
    return this.gold.updatePage(dto);
  }

  /** multipart/form-data with `image`; returns { url } to save with PUT /page. */
  @Post('image')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  @UseInterceptors(
    FileInterceptor('image', {
      storage: memoryStorage(),
      limits: { fileSize: 5 * 1024 * 1024 },
    }),
  )
  uploadImage(@UploadedFile() image?: { buffer: Buffer }) {
    return this.gold.uploadImage(image);
  }

  @Post('groups')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  createGroup(@Body() dto: CreateGroupDto) {
    return this.gold.createGroup(dto);
  }

  @Put('groups/order')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  reorderGroups(@Body() dto: OrderDto) {
    return this.gold.reorderGroups(dto.ids);
  }

  @Patch('groups/:id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  updateGroup(
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: UpdateGroupDto,
  ) {
    return this.gold.updateGroup(id, dto);
  }

  @Delete('groups/:id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  deleteGroup(@Param('id', ParseUUIDPipe) id: string) {
    return this.gold.deleteGroup(id);
  }

  @Post('groups/:id/items')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  createItem(
    @Param('id', ParseUUIDPipe) groupId: string,
    @Body() dto: CreateItemDto,
  ) {
    return this.gold.createItem(groupId, dto);
  }

  @Put('groups/:id/items/order')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  reorderItems(
    @Param('id', ParseUUIDPipe) groupId: string,
    @Body() dto: OrderDto,
  ) {
    return this.gold.reorderItems(groupId, dto.ids);
  }

  @Put('prices')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  updatePrices(@Body() dto: PricesDto) {
    return this.gold.updatePrices(dto);
  }

  @Patch('items/:id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  updateItem(
    @Param('id', ParseUUIDPipe) id: string,
    @Body() dto: UpdateItemDto,
  ) {
    return this.gold.updateItem(id, dto);
  }

  @Delete('items/:id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  deleteItem(@Param('id', ParseUUIDPipe) id: string) {
    return this.gold.deleteItem(id);
  }
}
