/* landing.js - intro map: France fades in, the study region is highlighted;
   clicking it zooms the map into the region, then the dashboard underneath is revealed (Esc skips the intro). */
(function () {
  function init() {
    var lp = document.getElementById('landing');
    if (!lp) return;
    var svg = lp.querySelector('svg'), tip = lp.querySelector('.lp-tip'), sel = lp.querySelector('.region.sel');
    var nums = function (a) { return svg.getAttribute(a).split(' ').map(Number); };
    var france = nums('data-france'), zone = nums('data-zoom');
    var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    var state = 'intro';
    document.body.classList.add('lp-open');

    // The map itself fades in at once (landing.css). The pulse and the label start only after the heavy work underneath
    // is done: the page has loaded (charting library parsed) and the first dashboard chart has been drawn behind the intro
    // (about 0.6 s of work), or 3 s after load at the latest. Animating them during that work made them stutter.
    var started = false;
    function start() { if (started) return; started = true; requestAnimationFrame(function () { lp.classList.add('ready'); }); }
    function afterLoad() {
      var t0 = Date.now();
      (function poll() {
        if (document.querySelector('.js-plotly-plot .main-svg')) setTimeout(start, 200);
        else if (Date.now() - t0 > 3000) start();
        else setTimeout(poll, 100);
      })();
    }
    if (reduce) start(); else if (document.readyState === 'complete') afterLoad(); else window.addEventListener('load', afterLoad);

    // A viewBox that puts box b (x, y, w, h) inside the screen rectangle (left, top, width, height), in pixels.
    function frame(b, area) {
      var W = svg.clientWidth || window.innerWidth, H = svg.clientHeight || window.innerHeight;
      var s = Math.min(area[2] / b[2], area[3] / b[3]);
      var cx = b[0] + b[2] / 2, cy = b[1] + b[3] / 2, ax = area[0] + area[2] / 2, ay = area[1] + area[3] / 2;
      return [cx - ax / s, cy - ay / s, W / s, H / s];
    }
    function homeView() {
      var W = svg.clientWidth || window.innerWidth, H = svg.clientHeight || window.innerHeight;
      if (W >= 900) return frame(france, [W * 0.40, H * 0.06, W * 0.56, H * 0.84]);
      return frame(france, [W * 0.06, H * 0.42, W * 0.88, H * 0.50]);
    }
    function zoomView() {
      var W = svg.clientWidth || window.innerWidth, H = svg.clientHeight || window.innerHeight;
      return frame(zone, [W * 0.12, H * 0.10, W * 0.76, H * 0.72]);
    }
    var setView = function (v) { svg.setAttribute('viewBox', v.join(' ')); };
    setView(homeView());
    window.addEventListener('resize', function () { if (state === 'intro') setView(homeView()); });

    // Tooltip with the region's name
    lp.querySelectorAll('.region').forEach(function (g) {
      g.addEventListener('mousemove', function (e) {
        if (state !== 'intro') return;
        tip.textContent = g.getAttribute('data-name') + (g === sel ? ': click to explore' : '');
        tip.style.left = e.clientX + 14 + 'px'; tip.style.top = e.clientY + 14 + 'px';
        tip.classList.add('on');
      });
      g.addEventListener('mouseleave', function () { tip.classList.remove('on'); });
    });

    function reveal() {
      state = 'done';
      lp.classList.add('leaving');
      document.body.classList.remove('lp-open');
      setTimeout(function () {
        lp.remove();
        window.dispatchEvent(new Event('resize'));   // let the charts underneath re-measure
      }, reduce ? 0 : 700);
    }
    function go() {
      if (state !== 'intro') return;
      state = 'zooming';
      tip.classList.remove('on');
      lp.classList.add('zooming');
      if (reduce) { reveal(); return; }
      var from = svg.getAttribute('viewBox').split(' ').map(Number), to = zoomView(), t0 = null, dur = 1500;
      function step(ts) {
        if (t0 === null) t0 = ts;
        var p = Math.min(1, (ts - t0) / dur);
        var e = p < 0.5 ? 4 * p * p * p : 1 - Math.pow(-2 * p + 2, 3) / 2;   // ease in-out
        setView(from.map(function (v, i) { return v + (to[i] - v) * e; }));
        if (p < 1) requestAnimationFrame(step);
        else { lp.classList.add('zoomed'); setTimeout(reveal, 2000); }
      }
      requestAnimationFrame(step);
    }
    sel.addEventListener('click', go);
    sel.addEventListener('keydown', function (e) { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); go(); } });
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && state !== 'done') reveal(); });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init); else init();
})();
