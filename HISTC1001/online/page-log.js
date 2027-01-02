/**
 * HIST C1001 — Page view log
 * Add at the end of every content page, after supabase-config.js:
 *   <script src="../page-log.js" data-week="w1" data-page="reading-1"></script>
 * Rows are stored with week_id 'c1001-w1' etc. so they stay separate from
 * HIST C1002, which shares the same Supabase tables.
 */
(function () {
  try {
    var me = document.currentScript, week = me.getAttribute('data-week');
    var t = JSON.parse(localStorage.getItem('histc1001_access_' + week) || '{}');
    if (t.granted && t.name) {
      sbInsert('page_views', {
        student_name: t.name, student_w_num: t.wnum || '',
        week_id: 'c1001-' + week, page: me.getAttribute('data-page')
      }).catch(function () {});
    }
  } catch (e) {}
})();
