/**
 * HIST C1001 — Reading notes (shared by reading and primary source pages)
 * - Saves each .answer-area to this browser under its data-key
 * - Tracks progress and word counts
 * - Allows pasting, but records it so the PDF can mark pasted answers
 * - generatePDF(): builds the notes PDF from the page's NOTES object
 *   (see week1/primary-sources.html) and logs the download to Supabase
 */
(function () {
  var areas = document.querySelectorAll('.answer-area');
  function words(s) { s = s.trim(); return s ? s.split(/\s+/).length : 0; }
  function byId(id) { return document.getElementById(id); }

  function showCount(ta) {
    var n = words(ta.value), el = byId('wc_' + ta.id);
    el.textContent = n + ' word' + (n === 1 ? '' : 's');
    el.className = 'word-count ' + (n === 0 ? '' : n < 30 ? 'low' : 'good');
  }
  function showProgress() {
    var n = 0;
    areas.forEach(function (ta) { if (words(ta.value) >= 10) n++; });
    byId('progressBar').style.width = Math.round(n / areas.length * 100) + '%';
    byId('progressLabel').textContent = n + ' of ' + areas.length + ' answered';
  }
  function save(ta) {
    try { localStorage.setItem(ta.dataset.key, ta.value); } catch (e) { return; }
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
      timer = setTimeout(function () { save(ta); }, 600);
    });
    ta.addEventListener('blur', function () { clearTimeout(timer); save(ta); });
  });
  /* ── Pasting is allowed, but marked in the PDF ──
     Kept under the answer's key + '_paste' as {n, words}. Text the student
     copied from an answer box on this page is not counted, and clearing the
     answer clears its mark. */
  var ownCopy = '', lastPaste = 0;
  function squash(s) { return (s || '').replace(/\s+/g, ' ').trim(); }
  function countPaste(ta, text) {
    text = squash(text);
    lastPaste = Date.now();
    if (!text || text === ownCopy) return;
    var k = ta.dataset.key + '_paste', r = null;
    try { r = JSON.parse(localStorage.getItem(k)); } catch (e) {}
    r = r || { n: 0, words: 0 };
    r.n++; r.words += words(text);
    try { localStorage.setItem(k, JSON.stringify(r)); } catch (e) {}
    showPaste(ta);
  }
  function showPaste(ta) {
    var id = 'pm_' + ta.id, m = byId(id), on = false;
    try { on = !!localStorage.getItem(ta.dataset.key + '_paste'); } catch (e) {}
    if (!m) {
      if (!on) return;
      m = document.createElement('div');
      m.id = id; m.className = 'paste-msg'; m.setAttribute('role', 'status');
      m.style.cssText = 'font-size:0.85rem;color:#8c3a1e;margin-top:0.4rem;';
      ta.insertAdjacentElement('afterend', m);
    }
    m.textContent = on ? 'This answer includes pasted text, which will be marked in your notes PDF. Put quotes in quotation marks.' : '';
  }
  areas.forEach(function (ta) {
    function remember() { ownCopy = squash(ta.value.slice(ta.selectionStart, ta.selectionEnd)); }
    ta.addEventListener('copy', remember);
    ta.addEventListener('cut', remember);
    ta.addEventListener('dragstart', remember);
    ta.addEventListener('paste', function (e) { countPaste(ta, e.clipboardData && e.clipboardData.getData('text/plain')); });
    ta.addEventListener('drop', function (e) { countPaste(ta, e.dataTransfer && e.dataTransfer.getData('text/plain')); });
    // Some phone keyboards insert the clipboard without a paste event
    ta.addEventListener('beforeinput', function (e) {
      if (/^insertFrom(Paste|Drop|Yank)/.test(e.inputType) && Date.now() - lastPaste > 500) countPaste(ta, e.data);
    });
    ta.addEventListener('input', function () {
      if (ta.value.trim()) return;
      try { localStorage.removeItem(ta.dataset.key + '_paste'); } catch (e) {}
      showPaste(ta);
    });
    showPaste(ta);
  });

  showProgress();
  window.saveAllAnswers = function () { areas.forEach(save); };
})();

function generatePDF() {
  var status = document.getElementById('pdfStatus');
  saveAllAnswers();
  var student = {};
  try { student = JSON.parse(localStorage.getItem('histc1001_access_' + NOTES.week) || '{}'); } catch (e) {}
  try {
    var doc = new window.jspdf.jsPDF({ unit: 'mm', format: 'letter' });
    var M = 20, W = 215.9, USE = W - M * 2, y = 36, q = 0, blank = 0, where = [];
    function room(h) { if (y + h > 262) { doc.addPage(); y = M; } }

    doc.setFillColor(26, 21, 16); doc.rect(0, 0, W, 28, 'F');
    doc.setTextColor(247, 242, 232);
    doc.setFont('helvetica', 'bold'); doc.setFontSize(14);
    doc.text('HIST C1001 — Reading Notes', M, 13);
    doc.setFont('helvetica', 'normal'); doc.setFontSize(9);
    doc.text(NOTES.title, M, 20);
    doc.text((student.name || 'Student') + (student.wnum ? '  ·  ' + student.wnum : ''), W - M, 20, { align: 'right' });

    function pasted(key) {
      try { return JSON.parse(localStorage.getItem(key + '_paste')) || { n: 0, words: 0 }; } catch (e) { return { n: 0, words: 0 }; }
    }
    var marked = 0;
    NOTES.parts.forEach(function (part) {
      part.labels.forEach(function (l, i) { if (pasted(part.prefix + (i + 1)).n) marked++; });
    });
    doc.setFont('helvetica', 'normal'); doc.setFontSize(8.5);
    if (marked) doc.setTextColor(140, 58, 30); else doc.setTextColor(120, 110, 100);
    doc.text(marked ? 'Pasted text in ' + marked + ' answer' + (marked === 1 ? '' : 's') + ' (marked below).'
                   : 'No pasted text recorded.', M, y); y += 7;

    NOTES.parts.forEach(function (part) {
      room(30);
      doc.setFillColor(237, 229, 212); doc.rect(M, y, USE, 8, 'F');
      doc.setFont('helvetica', 'bold'); doc.setFontSize(10); doc.setTextColor(26, 21, 16);
      doc.text(part.heading, M + 3, y + 5.5); y += 14;
      part.labels.forEach(function (label, i) {
        var a = '';
        try { a = (localStorage.getItem(part.prefix + (i + 1)) || '').trim(); } catch (e) {}
        if (!a) { blank++; if (where.indexOf(part.heading) < 0) where.push(part.heading); }
        room(21);
        doc.setFont('helvetica', 'bold'); doc.setFontSize(9); doc.setTextColor(154, 111, 42);
        doc.text('Q' + (++q) + ' — ' + label, M, y); y += 5;
        var pa = pasted(part.prefix + (i + 1));
        if (pa.n) {
          doc.setFont('helvetica', 'italic'); doc.setFontSize(8.5); doc.setTextColor(140, 58, 30);
          doc.text('Includes pasted text: about ' + pa.words + ' word' + (pa.words === 1 ? '' : 's') + (pa.n > 1 ? ', in ' + pa.n + ' pastes' : ''), M, y); y += 5;
        }
        doc.setFont('helvetica', 'normal'); doc.setFontSize(9.5); doc.setTextColor(58, 48, 40);
        doc.splitTextToSize(a || '[No answer recorded]', USE).forEach(function (line) { room(5); doc.text(line, M, y); y += 5; });
        y += 5;
      });
    });
    var pages = doc.internal.getNumberOfPages();
    for (var p = 1; p <= pages; p++) {
      doc.setPage(p); doc.setFontSize(7.5); doc.setTextColor(150, 140, 130);
      doc.text('HIST C1001 · Spring 2027 · profhauselmann.org', M, 272);
      doc.text('Page ' + p + ' of ' + pages, W - M, 272, { align: 'right' });
    }
    doc.save(NOTES.file);
    try {
      sbInsert('pdf_downloads', { student_name: student.name || 'Student', student_w_num: student.wnum || '',
        week_id: 'c1001-' + NOTES.week, filename: NOTES.file }).catch(function () {});
    } catch (e) {}
    status.textContent = blank
      ? 'PDF saved, but ' + blank + ' of ' + q + ' answers are blank (' + where.join('; ') + '). Finish them and download again before you submit.'
      : '✓ PDF saved. Upload it to Canvas to complete the assignment.';
  } catch (err) {
    status.textContent = 'Error generating the PDF. Reload the page and try again; your answers are saved.';
    console.error(err);
  }
}
