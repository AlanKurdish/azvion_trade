import { io } from 'socket.io-client';
import { renewLogin } from './api';

/**
 * Opens a live connection for a signed-in admin and calls the handlers by event name.
 * Returns the function that closes it.
 *
 * A login token lasts only 15 minutes, so every connect and reconnect sends the newest one,
 * and when the server refuses it (the panel was left closed for a while) it is renewed once.
 */
export function openAdminSocket(handlers: Record<string, (data: never) => void>): () => void {
  if (!localStorage.getItem('admin_token')) return () => {};
  const socket = io('/ws', {
    auth: (send) => send({ token: localStorage.getItem('admin_token') }),
    transports: ['websocket'],
  });
  let closed = false;
  let renewed = false;
  socket.on('authenticated', async (answer: { success: boolean }) => {
    if (answer.success) {
      renewed = false;
      return;
    }
    if (renewed) return;
    renewed = true;
    // The server has closed the connection, and socket.io does not reopen one closed that way.
    if ((await renewLogin()) && !closed) socket.disconnect().connect();
  });
  for (const [event, handler] of Object.entries(handlers)) {
    socket.on(event, handler as (data: unknown) => void);
  }
  return () => {
    closed = true;
    socket.disconnect();
  };
}
