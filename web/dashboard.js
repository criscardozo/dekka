/* iPad dashboard. ES5 only, see common.js. */
(function () {
  'use strict';

  var H = window.Hub;
  var el = H.el;
  var state = null;
  var keypadSignature = '';

  function $(id) { return document.getElementById(id); }

  // ---------- Clock ----------

  function renderClock() {
    var t = H.now();
    $('time').textContent = H.hhmm(t);
    $('date').textContent = H.longDate(t);
    // Dim the screen late at night so the iPad is not a lamp on the desk.
    var hour = new Date(t).getHours();
    document.body.className = (hour >= 23 || hour < 7) ? 'night' : '';
  }

  // ---------- Header ----------

  function renderWeather(w) {
    var box = $('weather');
    H.clear(box);
    if (!w) return;
    box.appendChild(el('div', 'weather-icon', w.icon));
    var info = el('div', 'weather-info');
    info.appendChild(el('div', 'weather-temp', Math.round(w.temperature) + '°'));
    var detail = w.description;
    if (w.high !== null && w.high !== undefined && w.low !== null && w.low !== undefined) {
      detail += ' · ' + Math.round(w.high) + '° / ' + Math.round(w.low) + '°';
    }
    info.appendChild(el('div', 'weather-detail', detail));
    if (w.place) info.appendChild(el('div', 'weather-place', w.place));
    box.appendChild(info);
  }

  function renderMeetingPill(m) {
    var pill = $('meeting-pill');
    if (m.status === 'call') {
      pill.className = 'pill pill-call';
      pill.textContent = (m.cameraActive ? '● En llamada · cámara' : '● En llamada') +
        (m.title ? ' · ' + m.title : '');
    } else if (m.status === 'meeting') {
      pill.className = 'pill pill-meeting';
      pill.textContent = '● ' + (m.title || 'En reunión') + (m.until ? ' · hasta ' + H.hhmm(m.until) : '');
    } else if (m.next) {
      pill.className = 'pill pill-free';
      pill.textContent = 'Libre · ' + m.next.title + ' ' + H.untilText(m.next.start);
    } else {
      pill.className = 'pill pill-free';
      pill.textContent = 'Libre';
    }
  }

  function renderFocus(f) {
    var pill = $('focus-pill');
    if (f && f.name) {
      pill.textContent = '☾ ' + f.name;
      pill.style.display = '';
    } else {
      pill.style.display = 'none';
    }
  }

  // ---------- Agenda ----------

  function renderAgenda(s) {
    var box = $('agenda');
    H.clear(box);
    if (!s.calendar.available) {
      box.appendChild(el('div', 'empty warn', s.calendar.error || 'Calendario no disponible'));
      return;
    }
    var t = H.now();
    var events = s.events.filter(function (e) { return e.end > t; });
    if (!events.length) {
      box.appendChild(el('div', 'empty', 'Nada en la agenda'));
      return;
    }

    var allDay = events.filter(function (e) { return e.allDay; });
    var timed = events.filter(function (e) { return !e.allDay; });

    if (allDay.length) {
      var chips = el('div', 'allday');
      allDay.slice(0, 4).forEach(function (e) {
        var chip = el('span', 'chip', e.title);
        chip.style.borderColor = e.color;
        chips.appendChild(chip);
      });
      box.appendChild(chips);
    }

    if (!timed.length) {
      box.appendChild(el('div', 'empty', 'Sin reuniones'));
      return;
    }

    var lastDay = null;
    timed.slice(0, 12).forEach(function (e) {
      var day = H.dayKey(e.start);
      if (day !== lastDay) {
        box.appendChild(el('div', 'day-label', H.dayLabel(e.start)));
        lastDay = day;
      }
      var current = e.start <= t && t < e.end;
      var row = el('div', 'event' + (current ? ' event-now' : '') + (e.busy ? '' : ' event-free'));
      var bar = el('div', 'event-bar');
      bar.style.backgroundColor = e.color;
      row.appendChild(bar);

      var main = el('div', 'event-main');
      var time = el('div', 'event-time', H.hhmm(e.start) + ' – ' + H.hhmm(e.end));
      if (e.videoURL) time.appendChild(el('span', 'event-video', ' ▶︎ video'));
      main.appendChild(time);
      main.appendChild(el('div', 'event-title', e.title));
      if (current) {
        var progress = el('div', 'progress');
        var fill = el('div', 'progress-fill');
        fill.style.width = Math.min(100, Math.round(100 * (t - e.start) / (e.end - e.start))) + '%';
        progress.appendChild(fill);
        main.appendChild(progress);
      } else if (e.location && !e.videoURL) {
        main.appendChild(el('div', 'event-sub', e.location));
      }
      row.appendChild(main);

      row.appendChild(el('div', 'event-when', current ? 'ahora' : (e.start - t < 3 * 3600000 ? H.untilText(e.start) : '')));
      box.appendChild(row);
    });
  }

  // ---------- Notifications ----------

  function renderNotifications(n) {
    var box = $('notifications');
    H.clear(box);
    $('notif-count').textContent = n.available && n.total ? String(n.total) : '';
    if (!n.available) {
      box.appendChild(el('div', 'empty warn', n.error || 'Notificaciones no disponibles'));
      return;
    }
    if (!n.items.length) {
      box.appendChild(el('div', 'empty', 'Sin notificaciones pendientes'));
      return;
    }
    n.items.forEach(function (item) {
      var card = el('div', 'notif');
      var head = el('div', 'notif-head');
      head.appendChild(el('span', 'notif-app', item.appName));
      head.appendChild(el('span', 'notif-ago', H.agoText(item.date)));
      card.appendChild(head);
      var title = item.title || item.subtitle;
      if (title) card.appendChild(el('div', 'notif-title', title));
      if (item.title && item.subtitle) card.appendChild(el('div', 'notif-sub', item.subtitle));
      if (item.body) card.appendChild(el('div', 'notif-body', item.body));
      box.appendChild(card);
    });
  }

  // ---------- Claude ----------

  var CLAUDE_LABELS = {
    needs_input: 'Te necesita',
    finished: 'Tu turno',
    working: 'Trabajando…'
  };

  function renderClaude(sessions) {
    var box = $('claude');
    var panel = $('claude-panel');
    H.clear(box);
    var blocked = sessions.filter(function (s) { return s.state === 'needs_input'; }).length;
    panel.className = 'panel panel-narrow' + (blocked ? ' panel-alert' : '');
    if (!sessions.length) {
      box.appendChild(el('div', 'empty', 'Sin sesiones activas'));
      return;
    }
    sessions.forEach(function (s) {
      var card = el('div', 'claude claude-' + s.state);
      var head = el('div', 'claude-head');
      head.appendChild(el('span', 'claude-project', s.project));
      head.appendChild(el('span', 'claude-ago', H.agoText(s.updatedAt)));
      card.appendChild(head);
      card.appendChild(el('div', 'claude-state', CLAUDE_LABELS[s.state] || s.state));
      if (s.message) card.appendChild(el('div', 'claude-msg', s.message));
      box.appendChild(card);
    });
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
    renderWeather(state.weather);
    renderMeetingPill(state.meeting);
    renderFocus(state.focus);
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
  // Relative times ("en 5 min", "hace 3 min") drift without new data.
  setInterval(render, 20000);
})();
