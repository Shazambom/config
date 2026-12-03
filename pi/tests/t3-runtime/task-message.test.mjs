import assert from 'node:assert/strict';
import { test } from 'node:test';
import { hasExactTask } from './task-message.mjs';
const task = 'EXACT_TASK';
const root = "[T3 Code: this message came through T3 Code's tools, not from the user typing in this chat.]";
const child = '[T3 Code: the agent in T3 thread "parent-id" sent this message, not the user.]';
const messages = text => [{ role: 'user', content: [{ type: 'text', text }] }];
test('bare and precisely attributed root/child tasks', () => {
  assert(hasExactTask([{ role: 'user', content: task }], task));
  assert(hasExactTask(messages(task), task, 'parent-id'));
  assert(hasExactTask(messages(`${root}\n\n${task}`), task));
  assert(hasExactTask(messages(`${child}\n\n${task}`), task, 'parent-id'));
});
test('rejects wrong task, attribution, role and non-text blocks', () => {
  assert(!hasExactTask(messages(`${child}\n\n${task}`), task, 'other-parent'));
  assert(!hasExactTask(messages(`${root}\n\n${task}`), task, 'parent-id'));
  assert(!hasExactTask(messages(`${child}\n\n${task}`), task));
  for (const text of [`prefix ${task}`, `${task} suffix`, `${root}\n${task}`, `${root}\n\n${task}!`]) {
    assert(!hasExactTask(messages(text), task));
  }
  assert(!hasExactTask([{ role: 'assistant', content: task }], task));
  assert(!hasExactTask([{ role: 'user', content: [{ type: 'image', text: task }] }], task));
});
