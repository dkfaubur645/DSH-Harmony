import { NativeQuestion } from './NativeSessionModel';

/** Approval labels are opaque wire values. Never infer them from display text or option order. */
export function nativeQuestionDecision(question: NativeQuestion, allow: boolean, remember: boolean): string {
  const intent = question.intent;
  if (intent?.kind !== 'approval') return '';
  const labels = remember ? intent.remember : intent;
  if (!labels || labels.approve === labels.reject) return '';
  const label = allow ? labels.approve : labels.reject;
  return question.options?.some(option => option.label === label) ? label : '';
}
