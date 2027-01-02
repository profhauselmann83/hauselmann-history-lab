/**
 * HIST C1002 — Answer boxes on the Week 1 and Week 2 primary source pages
 * Saves each .answer-area to this browser under its data-key, tracks progress,
 * and gives the notes PDF its list of source answers.
 */
(function () {
  var areas = Array.prototype.slice.call(document.querySelectorAll('.answer-area'));
  function words(s) { s = s.trim(); return s ? s.split(/\s+/).length : 0; }
  function byId(id) { return document.getElementById(id); }
  // Chart cells can be short, so they count as answered at 3 words instead of 10
  function done(ta) { return words(ta.value) >= (Number(ta.dataset.min) || 10); }
  function showCount(ta) {
    var n = words(ta.value), el = byId('wc_' + ta.id);
    el.textContent = n + ' word' + (n === 1 ? '' : 's');
    el.className = 'word-count ' + (n === 0 ? '' : done(ta) ? 'good' : 'low');
  }
  function showProgress() {
    var n = areas.filter(done).length;
    byId('progressBar').style.width = Math.round(n / areas.length * 100) + '%';
    byId('progressLabel').textContent = n + ' of ' + areas.length + ' answered';
  }
  function store(ta) { try { localStorage.setItem(ta.dataset.key, ta.value); return true; } catch (e) { return false; } }
  function save(ta) {
    if (!store(ta)) return;
    var s = byId('si_' + ta.id);
    s.classList.add('visible');
    setTimeout(function () { s.classList.remove('visible'); }, 1500);
  }
  areas.forEach(function (ta) {
    var timer;
    try { ta.value = localStorage.getItem(ta.dataset.key) || ''; } catch (e) {}
    showCount(ta);
    ta.addEventListener('input', function () {
      showCount(ta); showProgress();
      clearTimeout(timer);
      timer = setTimeout(function () { timer = null; save(ta); }, 600);
    });
    ta.addEventListener('blur', function () { if (timer) { clearTimeout(timer); timer = null; save(ta); } });
  });
  showProgress();

  // For the PDF: [{ heading, items: [{ label, answer }] }], in page order
  window.sourceAnswers = function () {
    var out = [];
    areas.forEach(function (ta) {
      store(ta);
      if (!out.length || out[out.length - 1].heading !== ta.dataset.part) out.push({ heading: ta.dataset.part, items: [] });
      out[out.length - 1].items.push({ label: ta.dataset.label, answer: ta.value.trim() });
    });
    return out;
  };
  window.sourceTotals = function () { return { answered: areas.filter(done).length, total: areas.length }; };
})();
