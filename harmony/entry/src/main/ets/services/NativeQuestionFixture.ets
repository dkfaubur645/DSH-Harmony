import { NativeApprovalLabels, NativeFrame, NativeIntent, NativeOption, NativeQuestion } from './NativeSessionModel';

export function nativeQuestionFixture(state: string, sessionId: string): NativeFrame | null {
  if (state !== 'question-approval-timeout' && state !== 'question-approval-held') return null;
  const frame = new NativeFrame();
  frame.type = 'interaction';
  frame.connectionId = sessionId;
  frame.eventId = 'mock-' + state;
  frame.interaction = 'user-questions/request';
  frame.remainingMs = state === 'question-approval-held' ? -1 : 60000;
  const question = new NativeQuestion();
  question.id = 'mock-application';
  question.header = '应用访问审批';
  question.question = '允许操作示例编辑器吗？';
  question.detail = '仅限示例工作区中的编辑器窗口。';
  const intent = new NativeIntent();
  intent.kind = 'approval';
  intent.approve = 'Allow once';
  intent.reject = 'Deny once';
  const persistent = new NativeApprovalLabels();
  persistent.approve = 'Always allow';
  persistent.reject = 'Always deny';
  intent.remember = persistent;
  question.intent = intent;
  [intent.reject, persistent.approve, intent.approve, persistent.reject].forEach((label: string): void => {
    const option = new NativeOption();
    option.label = label;
    question.options.push(option);
  });
  frame.request.questions = [question];
  return frame;
}
