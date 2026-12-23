import {
  Controller,
  Get,
  Post,
  Patch,
  Delete,
  Body,
  Param,
  UseGuards,
  UseInterceptors,
  UploadedFile,
  BadRequestException,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { Role } from '@prisma/client';
import { SlideshowService } from './slideshow.service';
import { CreateSlideshowDto } from './dto/create-slideshow.dto';
import { UpdateSlideshowDto } from './dto/update-slideshow.dto';
import { JwtAuthGuard } from '../common/guards/jwt-auth.guard';
import { RolesGuard } from '../common/guards/roles.guard';
import { Roles } from '../common/decorators/roles.decorator';
import { pictureUpload } from '../common/uploads';

@Controller('slideshow')
export class SlideshowController {
  constructor(private slideshowService: SlideshowService) {}

  /** Public — active slides for the mobile app */
  @Get()
  findActive() {
    return this.slideshowService.findActive();
  }

  /** Admin — all slides including inactive */
  @Get('all')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  findAll() {
    return this.slideshowService.findAll();
  }

  /** Upload image and return the URL */
  @Post('upload')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  @UseInterceptors(FileInterceptor('image', pictureUpload('slideshow')))
  uploadImage(@UploadedFile() file: { filename: string }) {
    if (!file) {
      throw new BadRequestException('No image file provided');
    }
    return { imageUrl: `/uploads/slideshow/${file.filename}` };
  }

  @Post()
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  create(@Body() dto: CreateSlideshowDto) {
    return this.slideshowService.create(dto);
  }

  @Patch(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  update(@Param('id') id: string, @Body() dto: UpdateSlideshowDto) {
    return this.slideshowService.update(id, dto);
  }

  @Delete(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  remove(@Param('id') id: string) {
    return this.slideshowService.remove(id);
  }
}
