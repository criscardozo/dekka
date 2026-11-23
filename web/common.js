/*
 * Shared by the iPad dashboard and the phone status page.
 * Plain ES5 on purpose: no let/const, arrow functions, template literals, fetch or
 * Promises, so it runs on whatever Safari an old iPad is stuck on.
 */
(function (global) {
  'use strict';

  var DAYS = ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];
  var MONTHS = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio',
    'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

  function queryParam(name) {
    var match = new RegExp('[?&]' + name + '=([^&#]*)').exec(global.location.search);
    return match ? decodeURIComponent(match[1].replace(/\+/g, ' ')) : null;
  }

  // The token stays in the URL: a home-screen web app on iOS has its own storage,
  // separate from Safari's, so the saved URL itself must carry it.
  var token = queryParam('token') || '';

  // Difference between the Mac's clock and this device's, so countdowns agree.
  var clockOffset = 0;

  function now() {
    return new Date().getTime() + clockOffset;
  }

  function pad(n) {
    return n < 10 ? '0' + n : String(n);
  }

  function hhmm(ms) {
    var d = new Date(ms);
    return pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  function longDate(ms) {
    var d = new Date(ms);
    return DAYS[d.getDay()] + ' ' + d.getDate() + ' de ' + MONTHS[d.getMonth()];
  }

  function dayKey(ms) {
    var d = new Date(ms);
    return d.getFullYear() + '-' + d.getMonth() + '-' + d.getDate();
  }

  function dayLabel(ms) {
    var today = now();
    if (dayKey(ms) === dayKey(today)) return 'Hoy';
    if (dayKey(ms) === dayKey(today + 86400000)) return 'Mañana';
    var d = new Date(ms);
    var name = DAYS[d.getDay()];
    return name.charAt(0).toUpperCase() + name.slice(1) + ' ' + d.getDate();
  }

  /** "en 5 min", "en 2 h 10 min", "ahora". */
  function untilText(ms) {
    var minutes = Math.round((ms - now()) / 60000);
    if (minutes <= 0) return 'ahora';
    if (minutes < 60) return 'en ' + minutes + ' min';
    var h = Math.floor(minutes / 60);
    var m = minutes % 60;
    return 'en ' + h + ' h' + (m ? ' ' + m + ' min' : '');
  }

  /** "recién", "hace 5 min", "hace 3 h", "ayer". */
  function agoText(ms) {
    var minutes = Math.floor((now() - ms) / 60000);
    if (minutes < 1) return 'recién';
    if (minutes < 60) return 'hace ' + minutes + ' min';
    var hours = Math.floor(minutes / 60);
    if (hours < 24) return 'hace ' + hours + ' h';
    return hours < 48 ? 'ayer' : 'hace ' + Math.floor(hours / 24) + ' días';
  }

  /** Builds an element. Text always goes through textContent: notification
   *  bodies come from other people and must never be parsed as HTML. */
  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined && text !== null) node.textContent = String(text);
    return node;
  }

  function clear(node) {
    while (node.firstChild) node.removeChild(node.firstChild);
  }

  function request(method, path, callback) {
    var xhr = new XMLHttpRequest();
    var sep = path.indexOf('?') === -1 ? '?' : '&';
    xhr.open(method, path + sep + 'token=' + encodeURIComponent(token), true);
    xhr.timeout = 40000;
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      var body = null;
      try { body = JSON.parse(xhr.responseText); } catch (e) { /* not JSON */ }
      callback(xhr.status, body);
    };
    xhr.send(null);
  }

  /**
   * Live state: Server-Sent Events, falling back to polling if EventSource is
   * missing or keeps failing. onStatus(true|false) reports the connection.
   */
  function connect(onState, onStatus) {
    var source = null;
    var pollTimer = null;
    var failures = 0;

    function handle(state) {
      if (state && state.now) clockOffset = state.now - new Date().getTime();
      onStatus(true);
      onState(state);
    }

    function poll() {
      request('GET', '/api/state', function (status, body) {
        if (status === 200 && body) handle(body);
        else onStatus(false, status === 401 ? 'Token inválido: volvé a escanear el QR' : null);
        pollTimer = setTimeout(poll, 3000);
      });
    }

    function startSSE() {
      source = new EventSource('/events?token=' + encodeURIComponent(token));
      source.onmessage = function (event) {
        failures = 0;
        try { handle(JSON.parse(event.data)); } catch (e) { /* ignore malformed */ }
      };
      source.onerror = function () {
        failures += 1;
        onStatus(false);
        // EventSource reconnects by itself; after repeated failures (or a 401,
        // which closes it for good) fall back to polling, which also reports why.
        if (failures >= 5 || source.readyState === 2) {
          source.close();
          poll();
        }
      };
    }

    if (!token) {
      onStatus(false, 'Falta el token: abrí la URL del QR de Dekka');
      return;
    }
    if (global.EventSource) startSSE();
    else poll();
  }

  global.Hub = {
    token: token,
    now: now,
    pad: pad,
    hhmm: hhmm,
    longDate: longDate,
    dayKey: dayKey,
    dayLabel: dayLabel,
    untilText: untilText,
    agoText: agoText,
    el: el,
    clear: clear,
    request: request,
    connect: connect
  };
})(window);
