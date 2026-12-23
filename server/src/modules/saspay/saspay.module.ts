import { Module } from '@nestjs/common';
import { SaspayClient } from './saspay.client';
import { SaspayController } from './saspay.controller';
import { SaspayService } from './saspay.service';
import { SaspayWebhookController } from './saspay-webhook.controller';

@Module({
  controllers: [SaspayController, SaspayWebhookController],
  providers: [SaspayClient, SaspayService],
  exports: [SaspayService, SaspayClient],
})
export class SaspayModule {}
