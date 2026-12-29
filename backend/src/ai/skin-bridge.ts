/** Runs via docker exec -i only. No published ports, image files or payload logs. */
import { createServer, Socket } from 'node:net';
import { createInterface } from 'node:readline';
import { demoScope, workerPort } from './skin-worker';

if (require.main === module) {
  if (!demoScope() || process.argv[2] !== demoScope()) process.exit(2);
  let pending: Socket | undefined;
  let pendingId: string | undefined;
  const lines = createInterface({ input: process.stdin });
  lines.on('close', () => process.exit(0));
  lines.on('line', (line) => {
    if (!pending) return;
    const result = JSON.parse(line) as { id?: string };
    if (result.id && result.id !== pendingId) return;
    pending.end(line + '\n');
    pending = undefined;
  });
  const server = createServer((socket) => {
    socket.on('error', () => socket.destroy());
    socket.setTimeout(10500, () => socket.destroy());
    socket.on('close', () => {
      if (pending === socket) pending = undefined;
    });
    let request = '';
    socket.setEncoding('utf8');
    socket.on('data', (chunk) => {
      request += String(chunk);
      if (request.length > 17 * 1024 * 1024) return socket.destroy();
      if (!request.endsWith('\n')) return;
      socket.pause();
      if (request === 'ready\n') return socket.end('READY\n');
      if (pending) return socket.end('BUSY\n');
      try {
        const obj = JSON.parse(request) as { id: string };
        if (typeof obj.id !== 'string') return socket.destroy();
        pendingId = obj.id;
        pending = socket;
        process.stdout.write(JSON.stringify(obj) + '\n');
      } catch {
        socket.destroy();
      }
    });
  });
  server.on('error', () => process.exit(3));
  server.listen(workerPort, '127.0.0.1');
}
