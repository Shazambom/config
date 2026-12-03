// T3 0.1.11 attributes tool-origin messages; older hosts supplied bare text.
export function hasExactTask(messages, task, parentThreadId) {
  const header = parentThreadId === undefined
    ? "[T3 Code: this message came through T3 Code's tools, not from the user typing in this chat.]"
    : `[T3 Code: the agent in T3 thread "${parentThreadId}" sent this message, not the user.]`;
  const matches = text => text === task || text === `${header}\n\n${task}`;
  return messages.some(message => message.role === 'user' && (
    matches(message.content) || Array.isArray(message.content) &&
    message.content.some(part => part.type === 'text' && matches(part.text))
  ));
}
