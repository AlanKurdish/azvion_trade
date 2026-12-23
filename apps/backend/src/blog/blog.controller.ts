import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Patch,
  Post,
  Req,
  UseGuards,
  UseInterceptors,
  UploadedFile,
  BadRequestException,
} from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { Role } from '@prisma/client';
import {
  BlogService,
  CreateBlogPostDto,
  UpdateBlogPostDto,
} from './blog.service';
import { JwtAuthGuard } from '../common/guards/jwt-auth.guard';
import { RolesGuard } from '../common/guards/roles.guard';
import { Roles } from '../common/decorators/roles.decorator';
import { pictureUpload } from '../common/uploads';

@Controller('blog')
export class BlogController {
  constructor(private service: BlogService) {}

  // User: list posts (requires subscription)
  @Get()
  @UseGuards(JwtAuthGuard)
  list(@Req() req: any) {
    return this.service.listForUser(req.user.id);
  }

  // Admin: list every post
  @Get('admin/all')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  adminList() {
    return this.service.findAllAdmin();
  }

  /** Upload an image to /uploads/blog and return its URL — used both for
   * the post hero image and for inline images in the rich-text editor. */
  @Post('upload')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  @UseInterceptors(FileInterceptor('image', pictureUpload('blog')))
  uploadImage(@UploadedFile() file: { filename: string }) {
    if (!file) {
      throw new BadRequestException('No image file provided');
    }
    return { imageUrl: `/uploads/blog/${file.filename}` };
  }

  @Post()
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  create(@Body() dto: CreateBlogPostDto) {
    return this.service.create(dto);
  }

  @Patch(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  update(@Param('id') id: string, @Body() dto: UpdateBlogPostDto) {
    return this.service.update(id, dto);
  }

  @Delete(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  remove(@Param('id') id: string) {
    return this.service.remove(id);
  }
}
