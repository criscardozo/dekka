/*
 * iPad dashboard, built to be read at a glance from across the desk: one big
 * answer per card, colour instead of words, at most one line of text per item.
 * ES5 only (the iPad runs Safari 9), see common.js.
 */
(function () {
  'use strict';

  var H = window.Hub;
  var el = H.el;
  var state = null;
  var keypadSignature = '';

  function $(id) { return document.getElementById(id); }

  /** Countdown without the "en": "5 min", "2 h 10", "ahora". */
  function shortUntil(ms) {
    var minutes = Math.round((ms - H.now()) / 60000);
    if (minutes <= 0) return 'ahora';
    if (minutes < 60) return minutes + ' min';
    var h = Math.floor(minutes / 60);
    var m = minutes % 60;
    return h + ' h' + (m ? ' ' + H.pad(m) : '');
  }

  /** Replaces a card's content and class in one go. */
  function fill(card, className, children) {
    H.clear(card);
    card.className = className;
    for (var i = 0; i < children.length; i++) {
      if (children[i]) card.appendChild(children[i]);
    }
  }

  // ---------- Clock ----------

  function renderClock() {
    var t = H.now();
    $('time').textContent = H.hhmm(t);
    $('date').textContent = H.longDate(t);
    // Dim the screen late at night so the iPad is not a lamp on the desk.
    var hour = new Date(t).getHours();
    document.body.className = (hour >= 23 || hour < 7) ? 'night' : '';
  }

  // ---------- Status: free / meeting / call ----------

  function renderStatus(m, focus) {
    var label, detail, tone;
    if (m.status === 'call') {
      tone = 'call';
      label = 'En llamada';
      detail = m.title || (m.cameraActive ? 'Cámara encendida' : 'Micrófono abierto');
    } else if (m.status === 'meeting') {
      tone = 'meeting';
      label = 'En reunión';
      detail = m.until ? 'Termina en ' + shortUntil(m.until) : (m.title || '');
    } else {
      tone = 'free';
      label = 'Libre';
      detail = m.next ? 'Próxima en ' + shortUntil(m.next.start) : 'Sin reuniones';
    }
    fill($('status-card'), 'card card-status tone-' + tone, [
      el('div', 'status-label', label),
      el('div', 'status-detail', detail),
      focus && focus.name ? el('div', 'chip chip-focus', '☾ ' + focus.name) : null
    ]);
  }

  // ---------- Weather ----------

  function renderWeather(w) {
    var card = $('weather-card');
    if (!w) {
      fill(card, 'card card-weather is-empty', [el('div', 'weather-icon', '🌡️'), el('div', 'muted', 'Sin clima')]);
      return;
    }
    var range = (w.high !== null && w.high !== undefined && w.low !== null && w.low !== undefined)
      ? Math.round(w.high) + '° / ' + Math.round(w.low) + '°' : w.description;
    var top = el('div', 'weather-top');
    top.appendChild(el('span', 'weather-icon', w.icon));
    top.appendChild(el('span', 'weather-temp', Math.round(w.temperature) + '°'));
    fill(card, 'card card-weather', [top, el('div', 'weather-range', range)]);
  }

  // ---------- Agenda: the next few events as tiles ----------

  function eventTile(e, t) {
    var current = e.start <= t && t < e.end;
    var tile = el('div', 'tile' + (current ? ' tile-now' : ''));
    tile.style.borderLeftColor = e.color;

    var when = el('div', 'tile-when');
    when.appendChild(el('div', 'tile-time', current ? 'Ahora' : H.hhmm(e.start)));
    var soon = !current && e.start - t < 3 * 3600000;
    if (soon) when.appendChild(el('div', 'tile-countdown', shortUntil(e.start)));
    else if (!current && H.dayKey(e.start) !== H.dayKey(t)) when.appendChild(el('div', 'tile-day', H.dayLabel(e.start)));
    tile.appendChild(when);

    var main = el('div', 'tile-main');
    main.appendChild(el('div', 'tile-title', e.title));
    if (current) {
      var bar = el('div', 'progress');
      var done = el('div', 'progress-fill');
      done.style.width = Math.min(100, Math.round(100 * (t - e.start) / (e.end - e.start))) + '%';
      bar.appendChild(done);
      main.appendChild(bar);
    }
    tile.appendChild(main);
    if (e.videoURL) tile.appendChild(el('div', 'tile-badge', '▶'));
    return tile;
  }

  function renderAgenda(s) {
    var card = $('agenda-card');
    if (!s.calendar.available) {
      fill(card, 'card card-agenda is-empty', [el('div', 'big-icon', '📅'), el('div', 'muted', 'Sin permiso de Calendario')]);
      return;
    }
    var t = H.now();
    var events = s.events.filter(function (e) { return e.end > t; });
    var timed = events.filter(function (e) { return !e.allDay; });
    var allDay = events.length - timed.length;

    if (!timed.length) {
      fill(card, 'card card-agenda is-empty', [
        el('div', 'big-icon', '✓'),
        el('div', 'muted', 'Agenda libre'),
        allDay ? el('div', 'chip', '+' + allDay + ' todo el día') : null
      ]);
      return;
    }
    var children = [];
    timed.slice(0, 4).forEach(function (e) { children.push(eventTile(e, t)); });
    var more = timed.length - 4;
    var extras = [];
    if (more > 0) extras.push('+' + more + ' más');
    if (allDay) extras.push('+' + allDay + ' todo el día');
    if (extras.length) children.push(el('div', 'card-foot', extras.join(' · ')));
    fill(card, 'card card-agenda', children);
  }

  // ---------- Notifications: a count and the apps they come from ----------

  function renderNotifications(n) {
    var card = $('notif-card');
    if (!n.available) {
      fill(card, 'card card-notif is-empty', [el('div', 'big-icon', '🔒'), el('div', 'muted', 'Sin permiso')]);
      return;
    }
    if (!n.items.length) {
      fill(card, 'card card-notif is-empty', [el('div', 'big-number muted', '0'), el('div', 'muted', 'Sin notificaciones')]);
      return;
    }

    // Group by app, newest app first.
    var groups = [];
    var byApp = {};
    n.items.forEach(function (item) {
      var g = byApp[item.appName];
      if (!g) {
        g = byApp[item.appName] = { name: item.appName, count: 0 };
        groups.push(g);
      }
      g.count += 1;
    });

    var head = el('div', 'notif-head');
    head.appendChild(el('span', 'big-number', String(n.total)));
    head.appendChild(el('span', 'notif-caption', n.total === 1 ? 'pendiente' : 'pendientes'));
    var list = el('div', 'app-list');
    groups.slice(0, 4).forEach(function (g) {
      var row = el('div', 'app-row');
      row.appendChild(el('span', 'app-name', g.name));
      row.appendChild(el('span', 'app-count', String(g.count)));
      list.appendChild(row);
    });
    var rest = groups.length - 4;
    fill(card, 'card card-notif', [head, list, rest > 0 ? el('div', 'card-foot', '+' + rest + ' apps') : null]);
  }

  // ---------- Claude: does it need me? ----------

  function renderClaude(sessions) {
    var card = $('claude-card');
    var blocked = sessions.filter(function (s) { return s.state === 'needs_input'; });
    var finished = sessions.filter(function (s) { return s.state === 'finished'; });

    var tone, headline;
    if (blocked.length) { tone = 'alert'; headline = 'Te necesita'; }
    else if (finished.length) { tone = 'turn'; headline = 'Tu turno'; }
    else if (sessions.length) { tone = 'busy'; headline = 'Trabajando'; }
    else { tone = 'idle'; headline = 'Tranquilo'; }

    var head = el('div', 'claude-head');
    head.appendChild(el('span', 'claude-mark', '✳'));
    head.appendChild(el('span', 'claude-headline', headline));

    var list = el('div', 'session-list');
    sessions.slice(0, 4).forEach(function (s) {
      var row = el('div', 'session session-' + s.state);
      row.appendChild(el('span', 'dot'));
      row.appendChild(el('span', 'session-name', s.project));
      list.appendChild(row);
    });
    fill(card, 'card card-claude tone-' + tone, [head, sessions.length ? list : el('div', 'muted', 'Nada pendiente')]);
  }

  // ---------- Keypad ----------

  function renderKeypad(buttons) {
    var signature = JSON.stringify(buttons);
    if (signature === keypadSignature) return; // keep feedback state on re-render
    keypadSignature = signature;
    var pad = $('keypad');
    H.clear(pad);
    buttons.forEach(function (b) {
      var key = el('button', 'key');
      key.setAttribute('type', 'button');
      key.appendChild(el('span', 'key-icon', b.icon || '•'));
      key.appendChild(el('span', 'key-label', b.label));
      key.addEventListener('click', function () { press(b, key); }, false);
      pad.appendChild(key);
    });
  }

  function press(button, key) {
    if (key.className.indexOf('key-busy') !== -1) return;
    key.className = 'key key-busy';
    H.request('POST', '/api/action/' + encodeURIComponent(button.id), function (status, body) {
      var ok = status === 200 && body && body.ok;
      key.className = 'key ' + (ok ? 'key-ok' : 'key-error');
      if (!ok) showToast((body && body.error) || ('Error ' + status));
      setTimeout(function () { key.className = 'key'; }, 1200);
    });
  }

  var toastTimer = null;
  function showToast(text) {
    var box = $('offline');
    box.textContent = text;
    box.className = 'offline toast';
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { box.className = 'offline hidden'; }, 4000);
  }

  // ---------- Wiring ----------

  function render() {
    if (!state) return;
    renderStatus(state.meeting, state.focus);
    renderWeather(state.weather);
    renderAgenda(state);
    renderNotifications(state.notifications);
    renderClaude(state.claude);
    renderKeypad(state.buttons);
  }

  H.connect(function (s) {
    state = s;
    render();
  }, function (online, message) {
    var box = $('offline');
    if (box.className.indexOf('toast') !== -1) return;
    if (online) {
      box.className = 'offline hidden';
    } else {
      box.textContent = message || 'Sin conexión con la Mac…';
      box.className = 'offline';
    }
  });

  renderClock();
  setInterval(renderClock, 1000);
  // Countdowns drift without new data.
  setInterval(render, 20000);
})();
