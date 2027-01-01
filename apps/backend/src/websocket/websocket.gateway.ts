import {
  WebSocketGateway,
  WebSocketServer,
  OnGatewayConnection,
  OnGatewayDisconnect,
  SubscribeMessage,
  ConnectedSocket,
  MessageBody,
} from '@nestjs/websockets';
import { Logger } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { ConfigService } from '@nestjs/config';
import { Server, Socket } from 'socket.io';

@WebSocketGateway({
  namespace: '/ws',
  cors: {
    origin: '*',
  },
})
export class WsGateway implements OnGatewayConnection, OnGatewayDisconnect {
  @WebSocketServer()
  server: Server;

  private readonly logger = new Logger(WsGateway.name);
  private userSockets = new Map<string, Set<string>>(); // userId -> Set<socketId>
  private userRoles = new Map<string, string>(); // userId -> role

  /** The last price of every pair, set by the MetaTrader service (which needs this gateway itself). */
  lastPrices: () => any[] = () => [];

  constructor(
    private jwtService: JwtService,
    private configService: ConfigService,
  ) {}

  async handleConnection(client: Socket) {
    try {
      const token =
        client.handshake.auth?.token ||
        client.handshake.headers?.authorization?.replace('Bearer ', '');

      if (!token) {
        // Allow guest connections (prices only, no user-specific events)
        client.data.role = 'GUEST';
        client.emit('authenticated', { success: true, guest: true });
        this.logger.log(`Guest client connected: ${client.id}`);
        this.broadcastOnlineCount();
        return;
      }

      const payload = this.jwtService.verify(token, {
        secret: this.configService.get<string>('JWT_SECRET'),
      });

      client.data.userId = payload.sub;
      client.data.role = payload.role;

      // Track user's sockets and role
      if (!this.userSockets.has(payload.sub)) {
        this.userSockets.set(payload.sub, new Set());
      }
      this.userSockets.get(payload.sub)!.add(client.id);
      this.userRoles.set(payload.sub, payload.role);

      client.join(`user:${payload.sub}`);

      // Auto-join admin room for ADMIN users
      if (payload.role === 'ADMIN') {
        client.join('room:admin');
        this.logger.log(`Admin client joined room:admin: ${client.id}`);
      }

      client.emit('authenticated', { success: true });

      this.logger.log(`Client connected: ${client.id} (user: ${payload.sub}, role: ${payload.role})`);

      // Broadcast updated online count
      this.broadcastOnlineCount();
    } catch {
      client.emit('authenticated', { success: false });
      client.disconnect();
    }
  }

  handleDisconnect(client: Socket) {
    const userId = client.data?.userId;
    if (userId) {
      this.userSockets.get(userId)?.delete(client.id);
      if (this.userSockets.get(userId)?.size === 0) {
        this.userSockets.delete(userId);
        this.userRoles.delete(userId);
      }
    }
    this.logger.log(`Client disconnected: ${client.id}`);

    // Broadcast updated online count
    this.broadcastOnlineCount();
  }

  // --- Online users count ---

  private getOnlineUserCount(): number {
    let count = 0;
    for (const [userId] of this.userSockets) {
      if (this.userRoles.get(userId) !== 'ADMIN') {
        count++;
      }
    }
    return count;
  }

  private broadcastOnlineCount() {
    const count = this.getOnlineUserCount();
    // Send to admins
    this.emitToAdmins('admin:online-users', { count });
    // Send to all clients
    this.server.emit('online:count', { count });
  }

  @SubscribeMessage('subscribe:prices')
  handleSubscribePrices(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { symbols: string[] },
  ) {
    const names = data.symbols ?? (data as any).symbolIds ?? [];
    for (const name of names) {
      client.join(`price:${name}`);
    }
    this.logger.log(
      `Client ${client.id} subscribed to prices: ${names.join(', ')}`,
    );
    // The next price may be days away: the market can be closed. All pairs, as in every broadcast,
    // because an app that was not connected yet only names the pairs of its last screen.
    const last = this.lastPrices();
    if (last.length > 0) client.emit('price:update:all', last);
    return { event: 'subscribed', data: { symbols: names } };
  }

  @SubscribeMessage('unsubscribe:prices')
  handleUnsubscribePrices(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { symbols: string[] },
  ) {
    const names = data.symbols ?? (data as any).symbolIds ?? [];
    for (const name of names) {
      client.leave(`price:${name}`);
    }
  }

  @SubscribeMessage('subscribe:trade')
  handleSubscribeTrade(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { tradeId: string },
  ) {
    client.join(`trade:${data.tradeId}`);
  }

  @SubscribeMessage('unsubscribe:trade')
  handleUnsubscribeTrade(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { tradeId: string },
  ) {
    client.leave(`trade:${data.tradeId}`);
  }

  // --- Methods called by other services ---

  emitToUser(userId: string, event: string, data: any) {
    this.server.to(`user:${userId}`).emit(event, data);
  }

  emitPriceUpdate(symbolId: string, priceData: any) {
    this.server.to(`price:${symbolId}`).emit('price:update', priceData);
  }

  emitTradePnl(tradeId: string, pnlData: any) {
    this.server.to(`trade:${tradeId}`).emit('trade:pnl', pnlData);
  }

  broadcastToAll(event: string, data: any) {
    this.server.emit(event, data);
  }

  // --- Admin-specific methods ---

  emitToAdmins(event: string, data: any) {
    this.server.to('room:admin').emit(event, data);
  }

  emitAdminTradeOpened(trade: any) {
    this.emitToAdmins('admin:trade:opened', trade);
  }

  emitAdminTradeClosed(trade: any) {
    this.emitToAdmins('admin:trade:closed', trade);
  }

  emitAdminTradePnl(pnlData: any) {
    this.emitToAdmins('admin:trade:pnl', pnlData);
  }

  emitAdminMtPositions(positions: any[]) {
    this.emitToAdmins('admin:mt:positions', positions);
  }

  emitAdminPriceUpdate(prices: any[]) {
    this.emitToAdmins('admin:prices', prices);
  }
}
