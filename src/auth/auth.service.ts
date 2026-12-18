import { Injectable, UnauthorizedException, ConflictException, BadRequestException } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { RegisterDto, LoginDto } from './dto/auth.dto';
import { PrismaService } from '../prisma.service';
import * as bcrypt from 'bcrypt';
import { Prisma } from '@prisma/client';
import { requireJwtSecret } from './jwt-secrets';

@Injectable()
export class AuthService {
  private readonly refreshSecret = requireJwtSecret('JWT_REFRESH_SECRET');

  constructor(
    private readonly prisma: PrismaService,
    private readonly jwtService: JwtService,
  ) {}

  async register(dto: RegisterDto) {
    // Kiểm tra xem user có cung cấp email không
    if (dto.email) {
      const existingUser = await this.findByEmail(dto.email);
      if (existingUser) {
        throw new ConflictException('Email already in use');
      }
    }

    const salt = await bcrypt.genSalt();
    const passwordHash = await bcrypt.hash(dto.password, salt);

    let user;
    try {
      user = await this.prisma.user.create({
        data: {
          email: dto.email,
          passwordHash,
          name: dto.name || null,
          phoneNumber: dto.phoneNumber || null,
          authProvider: 'LOCAL',
        },
      });
    } catch (e) {
      // Trùng email/số điện thoại: kiểm tra ở trên không đủ (số điện thoại không được kiểm, và hai request đua nhau
      // cùng qua bước kiểm tra), nên chặn lỗi unique của DB và trả 409 thay vì 500.
      if (e instanceof Prisma.PrismaClientKnownRequestError && e.code === 'P2002') {
        const phone = String(e.meta?.target ?? '').includes('phone');
        throw new ConflictException(phone ? 'Phone number already in use' : 'Email already in use');
      }
      throw e;
    }

    return this.generateTokens(user.id, user.email || "", user.name, user.avatarUrl);
  }

  async login(dto: LoginDto) {
    const user = await this.findByEmail(dto.email);

    if (!user || user.deletedAt || !user.passwordHash) {
      throw new UnauthorizedException('Invalid credentials');
    }

    const isPasswordValid = await bcrypt.compare(dto.password, user.passwordHash);

    if (!isPasswordValid) {
      throw new UnauthorizedException('Invalid credentials');
    }

    return this.generateTokens(user.id, user.email || "", user.name, user.avatarUrl);
  }

  // Tìm không phân biệt hoa/thường để vẫn khớp tài khoản cũ lưu email có chữ hoa (email mới luôn lưu chữ thường)
  private findByEmail(email: string) {
    return this.prisma.user.findFirst({ where: { email: { equals: email, mode: 'insensitive' } } });
  }

  async refresh(refreshToken: string) {
    let payload: { sub: string; type?: string };
    try {
      payload = await this.jwtService.verifyAsync<{ sub: string; type?: string }>(refreshToken, {
        secret: this.refreshSecret,
      });
      if (payload.type !== 'refresh') throw new Error('Not a refresh token');
    } catch {
      throw new UnauthorizedException('Invalid or expired refresh token');
    }

    const user = await this.prisma.user.findUnique({ where: { id: payload.sub } });
    if (!user || user.deletedAt) {
      throw new UnauthorizedException('User no longer exists');
    }

    return this.generateTokens(user.id, user.email || '', user.name, user.avatarUrl);
  }

  async me(userId: string) {
    const user = await this.prisma.user.findUnique({ where: { id: userId } });
    if (!user || user.deletedAt) {
      throw new UnauthorizedException('User no longer exists');
    }
    return { userId: user.id, email: user.email, name: user.name, avatarUrl: user.avatarUrl };
  }

  /** Lưu (hoặc xóa, khi null) ảnh đại diện. Chỉ nhận URL nằm trong kho ảnh của app. */
  async updateAvatar(userId: string, avatarUrl: string | null) {
    if (avatarUrl) {
      const base = (process.env.S3_PUBLIC_BASE_URL || '').replace(/\/+$/, '');
      if (!base || !avatarUrl.startsWith(base + '/')) {
        throw new BadRequestException('Invalid avatar URL');
      }
    }
    const user = await this.prisma.user.update({ where: { id: userId }, data: { avatarUrl } });
    return { userId: user.id, email: user.email, name: user.name, avatarUrl: user.avatarUrl };
  }

  private async generateTokens(userId: string, email: string, name: string | null, avatarUrl: string | null = null) {
    const [accessToken, refreshToken] = await Promise.all([
      this.jwtService.signAsync({ sub: userId, email, type: 'access' }, {
        expiresIn: '15m',
      }),
      this.jwtService.signAsync({ sub: userId, email, type: 'refresh' }, {
        expiresIn: '7d',
        secret: this.refreshSecret,
      }),
    ]);

    return {
      accessToken,
      refreshToken,
      userId,
      email,
      name,
      avatarUrl,
    };
  }
}
