import { CanActivate, ExecutionContext, Injectable, UnauthorizedException } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';

export interface AuthPayload {
  sub: string;
  email: string;
  type: 'access' | 'refresh';
}

interface AuthedRequest {
  headers: Record<string, string | string[] | undefined>;
  user?: AuthPayload;
}

@Injectable()
export class JwtAuthGuard implements CanActivate {
  constructor(private readonly jwtService: JwtService) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const req = context.switchToHttp().getRequest<AuthedRequest>();
    const header = req.headers['authorization'];
    const value = Array.isArray(header) ? header[0] : header;
    const [scheme, token] = (value ?? '').split(' ');

    if (scheme !== 'Bearer' || !token) {
      throw new UnauthorizedException('Missing bearer token');
    }

    try {
      // Secret khác nhau đã chặn refresh token; kiểm tra thêm claim type phòng khi cấu hình sai
      const payload = await this.jwtService.verifyAsync<AuthPayload>(token);
      if (payload.type !== 'access') throw new Error('Not an access token');
      req.user = payload;
      return true;
    } catch {
      throw new UnauthorizedException('Invalid or expired token');
    }
  }
}
