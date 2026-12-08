// YS STORE — shared helpers: Supabase client, auth, data, rendering.
// Loaded after store/config.js and the Supabase UMD script.
(function () {
  var cfg = window.YS_STORE_CONFIG || {};
  var configured = !!(cfg.SUPABASE_URL && cfg.SUPABASE_ANON_KEY &&
    cfg.SUPABASE_URL.indexOf('YOUR-PROJECT') === -1 &&
    cfg.SUPABASE_ANON_KEY.indexOf('YOUR-ANON-KEY') === -1);
  var client = null;

  function sb() {
    if (!configured) return null;
    if (!client) client = window.supabase.createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY);
    return client;
  }

  async function getSession() {
    var c = sb();
    if (!c) return null;
    var r = await c.auth.getSession();
    return r.data ? r.data.session : null;
  }

  async function getProfile(userId) {
    var c = sb();
    if (!c || !userId) return null;
    var r = await c.from('profiles').select('id,name,age,is_admin').eq('id', userId).maybeSingle();
    return r.data || null;
  }

  // Make sure a profiles row exists (safety net if the signup trigger missed).
  async function ensureProfile(session) {
    var c = sb();
    if (!c || !session || !session.user) return null;
    var p = await getProfile(session.user.id);
    if (p) return p;
    var meta = session.user.user_metadata || {};
    var age = meta.age ? parseInt(meta.age, 10) : null;
    await c.from('profiles').upsert({
      id: session.user.id,
      name: meta.name || '',
      age: (age && age >= 1 && age <= 120) ? age : null
    }, { onConflict: 'id' });
    return getProfile(session.user.id);
  }

  async function signOut() {
    var c = sb();
    if (c) await c.auth.signOut();
    location.reload();
  }

  // All apps, ordered. RLS decides what the caller may see:
  // public + unlisted are readable by anyone (unlisted = not listed, open by direct link),
  // subscribers-only rows are readable only when logged in.
  async function fetchApps() {
    var c = sb();
    if (!c) return { data: null, error: new Error('Store backend is not configured yet.') };
    return c.from('apps').select('*').order('sort_order', { ascending: true });
  }

  // Visible in the store listing / search. Unlisted never appears here.
  function visibleApps(apps, session) {
    return (apps || []).filter(function (a) {
      if (a.visibility === 'public') return true;
      if (a.visibility === 'subscribers') return !!session;
      return false; // unlisted
    });
  }

  async function fetchReviews(appId) {
    var c = sb();
    if (!c) return { data: [], error: new Error('Store backend is not configured yet.') };
    return c.from('reviews').select('id,app_id,user_id,rating,text,created_at')
      .eq('app_id', appId).eq('hidden', false)
      .order('created_at', { ascending: false });
  }

  async function fetchAllReviews() {
    var c = sb();
    if (!c) return { data: [], error: new Error('Store backend is not configured yet.') };
    return c.from('reviews').select('id,app_id,user_id,rating,text,created_at')
      .eq('hidden', false).order('created_at', { ascending: false });
  }

  // Map user_id -> display name, via profiles.
  async function fetchNames(userIds) {
    var c = sb();
    var out = {};
    if (!c || !userIds || !userIds.length) return out;
    var r = await c.from('profiles').select('id,name').in('id', userIds);
    (r.data || []).forEach(function (p) { out[p.id] = p.name || 'User'; });
    return out;
  }

  function ratingSummary(reviews) {
    var list = reviews || [];
    if (!list.length) return { avg: null, count: 0 };
    var sum = 0;
    list.forEach(function (r) { sum += r.rating; });
    return { avg: Math.round((sum / list.length) * 10) / 10, count: list.length };
  }

  function stars(avg) {
    if (avg === null || avg === undefined) return '';
    var full = Math.round(avg);
    var s = '';
    for (var i = 1; i <= 5; i++) s += (i <= full) ? '★' : '☆';
    return s;
  }

  function esc(s) {
    return String(s === null || s === undefined ? '' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }

  function fmtDate(iso) {
    try { return new Date(iso).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }); }
    catch (e) { return ''; }
  }

  function toast(msg) {
    var t = document.getElementById('toast');
    if (!t) { alert(msg); return; }
    t.textContent = msg;
    t.style.display = 'block';
    setTimeout(function () { t.style.display = 'none'; }, 3500);
  }

  window.YSStore = {
    configured: configured,
    sb: sb,
    getSession: getSession,
    getProfile: getProfile,
    ensureProfile: ensureProfile,
    signOut: signOut,
    fetchApps: fetchApps,
    visibleApps: visibleApps,
    fetchReviews: fetchReviews,
    fetchAllReviews: fetchAllReviews,
    fetchNames: fetchNames,
    ratingSummary: ratingSummary,
    stars: stars,
    esc: esc,
    fmtDate: fmtDate,
    toast: toast
  };
})();
