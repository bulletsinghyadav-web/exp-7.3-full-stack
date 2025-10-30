// server.js
// Single-file real-time chat with Socket.IO
// Run:
//   npm install express socket.io
//   node server.js
// Then open http://localhost:3000

const express = require('express');
const http = require('http');
const { Server } = require('socket.io');
const escapeHtml = (s='') => String(s).replace(/[&<>"'`=\/]/g, function (c) {
  return ({
    '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;', '/':'&#x2F;', '`':'&#x60;', '=':'&#x3D;'
  })[c];
});

const app = express();
const server = http.createServer(app);
const io = new Server(server);

// In-memory store: { socketId -> {username, room} } and room -> Set(socketId)
const USERS = new Map();

function getRoomUsers(room) {
  const users = [];
  for (const [sid, u] of USERS.entries()) {
    if (u.room === room) users.push({ id: sid, username: u.username });
  }
  return users;
}

// Serve index page + client script
const INDEX = `<!doctype html>
<html>
<head>
  <meta charset="utf-8" />
  <title>Socket.IO Chat — Single-file</title>
  <meta name="viewport" content="width=device-width,initial-scale=1" />
  <style>
    body{font-family:system-ui,-apple-system,Segoe UI,Roboto,Arial;margin:0;background:#f4f6fb}
    .wrap{max-width:1000px;margin:2rem auto;display:grid;grid-template-columns:1fr 320px;gap:1rem}
    .card{background:#fff;border-radius:8px;padding:1rem;box-shadow:0 1px 4px rgba(16,24,40,0.05)}
    header{display:flex;justify-content:space-between;align-items:center;margin-bottom:1rem}
    #messages{height:60vh;overflow:auto;padding:8px;border:1px solid #eee;border-radius:6px;background:#fafbff}
    .msg{margin-bottom:8px}
    .meta{font-size:0.85rem;color:#666}
    .me{font-weight:600}
    .system{color:#0b63ff;font-size:0.9rem;margin:6px 0}
    .typing{color:#999;font-size:0.9rem}
    .user{padding:8px 6px;border-bottom:1px dashed #eee}
    input, button, select {padding:8px;margin:6px 0;font-size:1rem}
    .controls{display:flex;gap:8px}
  </style>
</head>
<body>
  <div class="wrap">
    <div class="card">
      <header>
        <h2>Socket.IO Chat</h2>
        <div class="meta">Real-time demo • single file</div>
      </header>

      <div style="margin-bottom:10px">
        <input id="username" placeholder="Your name" />
        <input id="room" placeholder="Room name (e.g. lobby)" />
        <button id="joinBtn">Join Room</button>
        <button id="leaveBtn" disabled>Leave</button>
      </div>

      <div id="status" class="system">Not connected</div>

      <div id="messages" aria-live="polite"></div>
      <div id="typing" class="typing"></div>

      <form id="msgForm" style="margin-top:8px;display:flex;gap:8px">
        <input id="msgInput" placeholder="Type message..." style="flex:1" autocomplete="off" disabled />
        <button id="sendBtn" disabled>Send</button>
      </form>
    </div>

    <div class="card">
      <h3>Room Users</h3>
      <div id="usersList">—</div>
    </div>
  </div>

  <script src="/socket.io/socket.io.js"></script>
  <script>
    (function(){
      const socket = io();

      // UI
      const usernameEl = document.getElementById('username');
      const roomEl = document.getElementById('room');
      const joinBtn = document.getElementById('joinBtn');
      const leaveBtn = document.getElementById('leaveBtn');
      const statusEl = document.getElementById('status');
      const messagesEl = document.getElementById('messages');
      const msgForm = document.getElementById('msgForm');
      const msgInput = document.getElementById('msgInput');
      const sendBtn = document.getElementById('sendBtn');
      const usersList = document.getElementById('usersList');
      const typingEl = document.getElementById('typing');

      let currentRoom = null;
      let myName = null;
      let typingTimeout = null;

      function appendMessage(html, cls) {
        const div = document.createElement('div');
        div.className = 'msg ' + (cls || '');
        div.innerHTML = html;
        messagesEl.appendChild(div);
        messagesEl.scrollTop = messagesEl.scrollHeight;
      }

      joinBtn.addEventListener('click', () => {
        const name = (usernameEl.value || '').trim();
        const room = (roomEl.value || '').trim();
        if (!name || !room) return alert('Enter name and room');
        myName = name;
        socket.emit('join', { username: name, room });
      });

      leaveBtn.addEventListener('click', () => {
        socket.emit('leave');
      });

      // send message
      msgForm.addEventListener('submit', (e) => {
        e.preventDefault();
        const txt = msgInput.value.trim();
        if (!txt) return;
        socket.emit('message', { text: txt });
        msgInput.value = '';
        sendBtn.disabled = true;
      });

      // typing indicator
      msgInput.addEventListener('input', () => {
        socket.emit('typing', { typing: msgInput.value.length > 0 });
        if (typingTimeout) clearTimeout(typingTimeout);
        typingTimeout = setTimeout(() => {
          socket.emit('typing', { typing: false });
        }, 1500);
        sendBtn.disabled = msgInput.value.trim().length === 0;
      });

      // socket events
      socket.on('connect', () => {
        statusEl.textContent = 'Connected (socket id: ' + socket.id + ')';
      });

      socket.on('disconnect', () => {
        statusEl.textContent = 'Disconnected';
        appendMessage('<em>Disconnected from server</em>', 'system');
        // reset UI
        joinBtn.disabled = false;
        leaveBtn.disabled = true;
        msgInput.disabled = true;
        sendBtn.disabled = true;
        usersList.innerHTML = '—';
        typingEl.textContent = '';
      });

      socket.on('joined', (data) => {
        currentRoom = data.room;
        statusEl.textContent = 'In room: ' + data.room;
        appendMessage('<strong>' + escapeHtml(data.username) + '</strong> joined the room', 'system');
        joinBtn.disabled = true;
        leaveBtn.disabled = false;
        msgInput.disabled = false;
        sendBtn.disabled = true;
        // render users
        renderUsers(data.users);
      });

      socket.on('left', (data) => {
        appendMessage('<strong>' + escapeHtml(data.username) + '</strong> left the room', 'system');
        currentRoom = null;
        statusEl.textContent = 'Not connected';
        joinBtn.disabled = false;
        leaveBtn.disabled = true;
        msgInput.disabled = true;
        sendBtn.disabled = true;
        usersList.innerHTML = '—';
      });

      socket.on('message', (msg) => {
        // msg: { username, text, ts }
        const time = new Date(msg.ts).toLocaleTimeString();
        const who = msg.username === myName ? 'me me' : escapeHtml(msg.username);
        const left = '<span class="meta"><strong>' + escapeHtml(msg.username) + '</strong> • ' + escapeHtml(time) + '</span><div>' + escapeHtml(msg.text) + '</div>';
        const right = '<div class="me"><span class="meta">You • ' + escapeHtml(time) + '</span><div>' + escapeHtml(msg.text) + '</div></div>';
        appendMessage(msg.username === myName ? right : left);
      });

      socket.on('system', (txt) => {
        appendMessage('<em>' + escapeHtml(txt) + '</em>', 'system');
      });

      socket.on('roomUsers', (users) => {
        renderUsers(users);
      });

      socket.on('typing', (data) => {
        if (data.username === myName) return;
        typingEl.textContent = data.typing ? (data.username + ' is typing...') : '';
      });

      function renderUsers(users) {
        usersList.innerHTML = '';
        if (!users || users.length === 0) { usersList.innerHTML = '—'; return; }
        users.forEach(u => {
          const div = document.createElement('div');
          div.className = 'user';
          div.textContent = u.username + (u.id === socket.id ? ' (you)' : '');
          usersList.appendChild(div);
        });
      }

      // client-side escape helper to mirror server
      function escapeHtml(s='') {
        return String(s).replace(/[&<>"'`=\/]/g, function (c) {
          return ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;','/':'&#x2F;','`':'&#x60;','=':'&#x3D;'})[c];
        });
      }
    })();
  </script>
</body>
</html>
`;

// Serve UI
app.get('/', (req, res) => res.type('html').send(INDEX));

// Socket.IO handlers
io.on('connection', (socket) => {
  // track typing state per socket (optional)
  socket.typing = false;

  socket.on('join', (payload) => {
    try {
      const username = (payload && payload.username) ? String(payload.username).trim().slice(0, 40) : 'Anonymous';
      const room = (payload && payload.room) ? String(payload.room).trim().slice(0, 64) : 'lobby';

      // save user
      USERS.set(socket.id, { username, room });
      socket.join(room);

      // notify the joining user
      socket.emit('joined', {
        username,
        room,
        users: getRoomUsers(room)
      });

      // broadcast to room that someone joined
      socket.to(room).emit('message', { username: 'System', text: `${username} joined the room`, ts: Date.now() });
      // update room user list for everyone
      io.to(room).emit('roomUsers', getRoomUsers(room));
    } catch (err) {
      console.error('join error', err);
    }
  });

  socket.on('leave', () => {
    const u = USERS.get(socket.id);
    if (!u) return;
    const { username, room } = u;
    socket.leave(room);
    USERS.delete(socket.id);
    io.to(room).emit('message', { username: 'System', text: `${username} left the room`, ts: Date.now() });
    io.to(room).emit('roomUsers', getRoomUsers(room));
    socket.emit('left', { username, room });
  });

  socket.on('message', (payload) => {
    const u = USERS.get(socket.id);
    if (!u) {
      socket.emit('system', 'You are not in a room. Join a room first.');
      return;
    }
    const text = (payload && payload.text) ? String(payload.text).trim().slice(0, 1000) : '';
    if (!text) return;
    const msg = { username: u.username, text, ts: Date.now() };
    // emit to room (including sender)
    io.to(u.room).emit('message', msg);
  });

  socket.on('typing', (payload) => {
    const u = USERS.get(socket.id);
    if (!u) return;
    const typing = !!(payload && payload.typing);
    socket.typing = typing;
    // send to other clients in room
    socket.to(u.room).emit('typing', { username: u.username, typing });
  });

  socket.on('disconnect', (reason) => {
    const u = USERS.get(socket.id);
    if (!u) return;
    const { username, room } = u;
    USERS.delete(socket.id);
    socket.to(room).emit('message', { username: 'System', text: `${username} disconnected`, ts: Date.now() });
    io.to(room).emit('roomUsers', getRoomUsers(room));
  });
});

// Fallback
app.use((req, res) => res.status(404).send('Not found'));

// Start server
const PORT = process.env.PORT || 3000;
server.listen(PORT, () => {
  console.log('Server listening on http://localhost:' + PORT);
});
