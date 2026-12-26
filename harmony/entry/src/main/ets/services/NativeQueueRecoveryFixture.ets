import { NativeFrame, NativeQueueItem } from './NativeSessionModel';
import { NativeShowcaseInteraction, nativeShowcaseQueueItem } from './NativeShowcaseInteraction';

export function nativeRecoveryQueue(state: string): NativeQueueItem[] {
  if (state !== 'queue-resume' && state !== 'queue-steering') return [];
  const first = nativeShowcaseQueueItem('first', '先检查项目配置', []);
  const second = nativeShowcaseQueueItem('second', '再验证构建结果', []);
  if (state === 'queue-steering') first.placement = 'steering';
  return [first, second];
}

export function nativeQueueMutation(target: NativeShowcaseInteraction, input: Record<string, Object>): NativeFrame {
  if (input.operation === 'resumeQueue') {
    if (target.running || !target.queue.length) throw new Error('队列不可恢复');
    target.running = true;
  } else if (input.operation === 'updateQueue') {
    const item = target.queue.find((entry: NativeQueueItem): boolean => entry.id === input.itemId);
    if (!item) throw new Error('消息已消费');
    if (input.kind === 'remove') {
      target.queue = target.queue.filter((entry: NativeQueueItem): boolean => entry.id !== item.id);
    } else {
      const replacement = nativeShowcaseQueueItem(item.rpcId, '', []);
      replacement.placement = item.placement;
      if (input.kind === 'steer' && item.placement === 'queued' && target.running) {
        replacement.blocks = item.blocks;
        replacement.placement = 'steering';
      } else if (input.kind === 'edit' && typeof input.text === 'string') {
        replacement.blocks = nativeShowcaseQueueItem(item.rpcId, input.text, []).blocks;
      } else {
        throw new Error('此操作不可用');
      }
      target.queue = target.queue.map((entry: NativeQueueItem): NativeQueueItem =>
        entry.id === item.id ? replacement : entry);
    }
  }
  const frame = new NativeFrame();
  frame.type = 'state';
  frame.running = target.running;
  frame.waiting = target.waiting;
  frame.queueKnown = true;
  frame.queue = target.queue.slice();
  return frame;
}
