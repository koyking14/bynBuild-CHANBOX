'use strict';

const DB_NAME = 'chanbox-db';
const DB_VERSION = 1;
const STORE = 'channels';
const API_BASE = 'https://www.googleapis.com/youtube/v3';
let db;
let channels = [];
let pendingChannel = null;
let selectedChannelId = null;
let toastTimer;
let objectUrls = [];
let installPrompt = null;
let previewObjectUrl = null;

const $ = (id) => document.getElementById(id);
const dialogs = ['addDialog', 'detailDialog', 'settingsDialog'].reduce((acc, id) => (acc[id] = $(id), acc), {});

function openDB() {
  return new Promise((resolve, reject) => {
    if (!('indexedDB' in window)) return reject(new Error('متصفحك لا يدعم التخزين المحلي المطلوب.'));
    const request = indexedDB.open(DB_NAME, DB_VERSION);
    request.onupgradeneeded = () => {
      const database = request.result;
      if (!database.objectStoreNames.contains(STORE)) {
        const store = database.createObjectStore(STORE, { keyPath: 'channelId' });
        store.createIndex('createdAt', 'createdAt', { unique: false });
        store.createIndex('title', 'title', { unique: false });
      }
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error || new Error('تعذر فتح قاعدة البيانات.'));
  });
}

function storeRequest(mode, action, value) {
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE, mode);
    const store = tx.objectStore(STORE);
    let request;
    let result;
    try { request = value === undefined ? store[action]() : store[action](value); }
    catch (error) { reject(error); return; }
    request.onsuccess = () => { result = request.result; };
    request.onerror = () => reject(request.error || new Error('تعذرت العملية على قاعدة البيانات.'));
    tx.oncomplete = () => resolve(result);
    tx.onerror = () => reject(tx.error || new Error('تعذرت العملية على قاعدة البيانات.'));
    tx.onabort = () => reject(tx.error || new Error('تم إلغاء عملية الحفظ.'));
  });
}

async function loadChannels() {
  channels = (await storeRequest('readonly', 'getAll')) || [];
  channels.sort((a, b) => b.createdAt - a.createdAt);
  renderLibrary();
}

function notify(message, type = 'normal') {
  const toast = $('toast');
  toast.textContent = message;
  toast.dataset.type = type;
  toast.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => toast.classList.remove('show'), 3000);
}

function showError(message) {
  $('addError').textContent = message;
  $('addError').classList.remove('hidden');
}
function clearError() { $('addError').textContent = ''; $('addError').classList.add('hidden'); }

function formatDate(timestamp) {
  try { return new Intl.DateTimeFormat('ar-MA', { year: 'numeric', month: 'short', day: 'numeric' }).format(new Date(timestamp)); }
  catch { return new Date(timestamp).toLocaleDateString(); }
}
function escapeHtml(value = '') {
  return String(value).replace(/[&<>"']/g, (char) => ({ '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;' }[char]));
}
function makeInitial(title) { return (String(title || '؟').trim().charAt(0) || '؟').toUpperCase(); }
function revokeCardUrls() { objectUrls.forEach((url) => URL.revokeObjectURL(url)); objectUrls = []; }
function imageSource(channel) {
  if (channel.imageBlob instanceof Blob) {
    const url = URL.createObjectURL(channel.imageBlob);
    objectUrls.push(url);
    return url;
  }
  return '';
}

function renderLibrary() {
  revokeCardUrls();
  const query = $('searchInput').value.trim().toLocaleLowerCase();
  const sort = $('sortSelect').value;
  let visible = channels.filter((channel) => {
    const text = `${channel.title || ''} ${channel.handle || ''} ${channel.channelId || ''} ${channel.note || ''}`.toLocaleLowerCase();
    return !query || text.includes(query);
  });
  visible.sort((a, b) => {
    if (sort === 'oldest') return a.createdAt - b.createdAt;
    if (sort === 'az') return a.title.localeCompare(b.title, 'ar');
    if (sort === 'za') return b.title.localeCompare(a.title, 'ar');
    return b.createdAt - a.createdAt;
  });

  $('totalCount').textContent = channels.length;
  $('sideCount').textContent = channels.length;
  $('monthCount').textContent = channels.filter((item) => {
    const date = new Date(item.createdAt); const now = new Date();
    return date.getMonth() === now.getMonth() && date.getFullYear() === now.getFullYear();
  }).length;
  $('imageCount').textContent = channels.filter((item) => item.imageBlob instanceof Blob).length;
  $('resultLabel').textContent = `${visible.length} ${visible.length === 1 ? 'قناة' : 'قناة محفوظة'}`;

  const grid = $('channelGrid');
  grid.innerHTML = visible.map((channel) => {
    const src = imageSource(channel);
    const avatar = src
      ? `<img class="channel-avatar" src="${src}" alt="صورة ${escapeHtml(channel.title)}">`
      : `<div class="channel-avatar channel-initial" aria-label="صورة غير متاحة">${escapeHtml(makeInitial(channel.title))}</div>`;
    return `<article class="channel-card" data-id="${escapeHtml(channel.channelId)}" tabindex="0" role="button" aria-label="تفاصيل قناة ${escapeHtml(channel.title)}">
      <div class="channel-card-top"><span class="youtube-tag">YOUTUBE</span><button class="card-more" type="button" aria-label="خيارات القناة" data-detail="${escapeHtml(channel.channelId)}">···</button></div>
      ${avatar}<h3 title="${escapeHtml(channel.title)}">${escapeHtml(channel.title)}</h3><span class="channel-handle">${escapeHtml(channel.handle || channel.channelId)}</span>
      <div class="card-divider"></div><div class="card-meta"><span>${formatDate(channel.createdAt)}</span><span>● محفوظة</span></div>
    </article>`;
  }).join('');

  const hasAny = channels.length > 0;
  $('emptyState').classList.toggle('hidden', hasAny);
  $('noResults').classList.toggle('hidden', !hasAny || visible.length > 0);
  grid.classList.toggle('hidden', !hasAny || visible.length === 0);
}

function openDialog(dialog) {
  if (typeof dialog.showModal === 'function') dialog.showModal();
  else dialog.setAttribute('open', '');
}
function closeDialog(dialog) {
  if (typeof dialog.close === 'function') dialog.close();
  else dialog.removeAttribute('open');
}
function openAddDialog() {
  if (previewObjectUrl) { URL.revokeObjectURL(previewObjectUrl); previewObjectUrl = null; }
  pendingChannel = null;
  $('channelUrl').value = '';
  $('channelNote').value = '';
  $('customImage').value = '';
  $('channelPreview').classList.add('hidden');
  $('saveChannelBtn').disabled = true;
  $('apiNotice').classList.toggle('hidden', Boolean(localStorage.getItem('chanbox_api_key')));
  $('fetchChannelBtn').disabled = false;
  $('fetchChannelBtn').innerHTML = '<span>⌕</span> جلب بيانات القناة';
  clearError();
  openDialog(dialogs.addDialog);
  setTimeout(() => $('channelUrl').focus(), 100);
}
function openSettingsDialog() {
  $('apiKeyInput').value = localStorage.getItem('chanbox_api_key') || '';
  $('apiKeyInput').type = 'password';
  $('apiSavedMessage').classList.add('hidden');
  $('backupMessage').classList.add('hidden');
  openDialog(dialogs.settingsDialog);
}

function parseYouTubeUrl(rawValue) {
  let input = String(rawValue || '').trim();
  if (!input) throw new Error('الصق رابط قناة YouTube أولاً.');
  if (!/^https?:\/\//i.test(input)) input = `https://${input}`;
  let url;
  try { url = new URL(input); } catch { throw new Error('الرابط غير صالح. تحقق من كتابته ثم حاول مجدداً.'); }
  const host = url.hostname.toLowerCase().replace(/^www\./, '').replace(/^m\./, '');
  if (!['https:', 'http:'].includes(url.protocol)) throw new Error('استخدم رابط HTTPS من YouTube.');
  if (!['youtube.com', 'youtube-nocookie.com'].includes(host) && host !== 'youtu.be') {
    throw new Error('هذا ليس رابط YouTube. أضف رابط قناة من YouTube فقط.');
  }
  if (host === 'youtu.be' || url.pathname === '/watch' || url.pathname.startsWith('/shorts/') || url.pathname.startsWith('/live/')) {
    throw new Error('هذا رابط فيديو وليس رابط قناة. افتح صفحة القناة وانسخ رابطها.');
  }
  const segments = url.pathname.split('/').filter(Boolean).map((part) => decodeURIComponent(part));
  if (!segments.length) throw new Error('لم أستطع تحديد القناة من هذا الرابط.');
  if (segments[0] === 'channel' && segments[1] && /^UC[\w-]{22}$/.test(segments[1])) {
    return { kind: 'id', value: segments[1], canonical: `https://www.youtube.com/channel/${segments[1]}` };
  }
  if (segments[0].startsWith('@') && segments[0].length > 1) {
    const handle = segments[0].slice(1);
    return { kind: 'handle', value: handle, canonical: `https://www.youtube.com/@${encodeURIComponent(handle)}` };
  }
  if (segments[0] === 'c' && segments[1]) return { kind: 'custom', value: segments[1], canonical: `https://www.youtube.com/c/${encodeURIComponent(segments[1])}` };
  if (segments[0] === 'user' && segments[1]) return { kind: 'username', value: segments[1], canonical: `https://www.youtube.com/user/${encodeURIComponent(segments[1])}` };
  throw new Error('صيغة الرابط غير مدعومة. استخدم رابطاً يبدأ بـ @ أو /channel/ أو /c/ أو /user/.');
}

async function youtubeFetch(endpoint, params, apiKey) {
  const url = new URL(`${API_BASE}/${endpoint}`);
  Object.entries(params).forEach(([key, value]) => url.searchParams.set(key, value));
  url.searchParams.set('key', apiKey);
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 18000);
  try {
    const response = await fetch(url, { signal: controller.signal });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) {
      const reason = data?.error?.errors?.[0]?.reason;
      if (reason === 'quotaExceeded' || reason === 'dailyLimitExceeded') throw new Error('تم استهلاك حصة YouTube API لهذا اليوم. حاول غداً أو استخدم مفتاحاً آخر.');
      if (reason === 'keyInvalid' || reason === 'accessNotConfigured' || response.status === 403) throw new Error('مفتاح API غير صالح أو أن YouTube Data API v3 غير مفعّلة في مشروع Google Cloud.');
      throw new Error(data?.error?.message || `تعذر جلب بيانات YouTube (HTTP ${response.status}).`);
    }
    return data;
  } catch (error) {
    if (error.name === 'AbortError') throw new Error('استغرق الاتصال وقتاً أطول من اللازم. تحقق من الإنترنت وحاول مجدداً.');
    if (error instanceof TypeError) throw new Error('تعذر الاتصال بـ YouTube. تحقق من الإنترنت ثم أعد المحاولة.');
    throw error;
  } finally { clearTimeout(timeout); }
}

async function resolveChannel(reference, apiKey) {
  let response;
  if (reference.kind === 'id') {
    response = await youtubeFetch('channels', { part: 'snippet', id: reference.value }, apiKey);
  } else if (reference.kind === 'handle') {
    response = await youtubeFetch('channels', { part: 'snippet', forHandle: reference.value }, apiKey);
  } else if (reference.kind === 'username') {
    response = await youtubeFetch('channels', { part: 'snippet', forUsername: reference.value }, apiKey);
  } else {
    const search = await youtubeFetch('search', { part: 'snippet', type: 'channel', maxResults: '1', q: reference.value }, apiKey);
    const id = search?.items?.[0]?.snippet?.channelId || search?.items?.[0]?.id?.channelId;
    if (!id) throw new Error('لم يتم العثور على قناة بهذا الرابط المخصص. جرّب رابط @handle أو رابط /channel/.');
    response = await youtubeFetch('channels', { part: 'snippet', id }, apiKey);
  }
  const item = response?.items?.[0];
  if (!item?.id || !item?.snippet) throw new Error('لم يتم العثور على قناة مطابقة. تأكد أن الرابط يعود إلى قناة عامة.');
  const thumbnails = item.snippet.thumbnails || {};
  const imageUrl = thumbnails.maxres?.url || thumbnails.high?.url || thumbnails.medium?.url || thumbnails.default?.url || '';
  if (!imageUrl) throw new Error('وجدت القناة، لكن YouTube لم يُرجع صورة لها. لا يمكن حفظها دون صورة أصلية.');
  return {
    channelId: item.id,
    title: item.snippet.title || 'قناة بدون اسم',
    handle: item.snippet.customUrl || (reference.kind === 'handle' ? `@${reference.value}` : item.id),
    url: `https://www.youtube.com/channel/${item.id}`,
    imageUrl
  };
}

async function downloadImage(url) {
  const response = await fetch(url, { mode: 'cors' });
  if (!response.ok) throw new Error('تعذر تنزيل صورة القناة الأصلية. جرّب صورة يدوية من جهازك.');
  const blob = await response.blob();
  if (!blob.type.startsWith('image/')) throw new Error('المصدر لم يُرجع ملف صورة صالحاً.');
  if (blob.size > 8 * 1024 * 1024) throw new Error('صورة القناة أكبر من الحد المسموح (8 ميغابايت).');
  return blob;
}

async function fetchChannel() {
  clearError();
  const apiKey = (localStorage.getItem('chanbox_api_key') || '').trim();
  if (!apiKey) {
    showError('أدخل مفتاح YouTube Data API v3 في الإعدادات أولاً، ثم أعد المحاولة.');
    return;
  }
  const button = $('fetchChannelBtn');
  button.disabled = true;
  button.textContent = 'جارٍ جلب بيانات القناة…';
  $('saveChannelBtn').disabled = true;
  $('channelPreview').classList.add('hidden');
  try {
    const reference = parseYouTubeUrl($('channelUrl').value);
    const channel = await resolveChannel(reference, apiKey);
    if (channels.some((item) => item.channelId === channel.channelId)) throw new Error('هذه القناة محفوظة بالفعل في مكتبتك.');
    channel.imageBlob = null;
    channel.createdAt = Date.now();
    channel.note = '';
    pendingChannel = channel;
    if (previewObjectUrl) URL.revokeObjectURL(previewObjectUrl);
    $('previewImage').src = channel.imageUrl;
    $('previewTitle').textContent = channel.title;
    $('previewHandle').textContent = channel.handle;
    $('previewChannelId').textContent = channel.channelId;
    $('channelPreview').classList.remove('hidden');
    $('apiNotice').classList.add('hidden');
    try {
      channel.imageBlob = await downloadImage(channel.imageUrl);
      previewObjectUrl = URL.createObjectURL(channel.imageBlob);
      $('previewImage').src = previewObjectUrl;
      $('saveChannelBtn').disabled = false;
      notify('تم جلب القناة وحفظ صورتها الأصلية محلياً.');
    } catch (imageError) {
      $('saveChannelBtn').disabled = true;
      showError(`${imageError.message} اختر ملف الصورة الأصلية من جهازك لإكمال الحفظ.`);
    }
  } catch (error) {
    showError(error.message || 'حدث خطأ غير متوقع أثناء جلب القناة.');
  } finally {
    button.disabled = false;
    button.innerHTML = '<span>⌕</span> جلب بيانات القناة';
  }
}

async function savePendingChannel() {
  if (!pendingChannel) return;
  try {
    const existing = await storeRequest('readonly', 'get', pendingChannel.channelId);
    if (existing) throw new Error('هذه القناة محفوظة بالفعل.');
    const note = $('channelNote').value.trim();
    const record = { ...pendingChannel, note, createdAt: Date.now() };
    await storeRequest('readwrite', 'put', record);
    closeDialog(dialogs.addDialog);
    pendingChannel = null;
    await loadChannels();
    notify('تم حفظ القناة وصورتها على جهازك.');
  } catch (error) { showError(error.message || 'تعذر حفظ القناة.'); }
}

function openDetails(channelId) {
  const channel = channels.find((item) => item.channelId === channelId);
  if (!channel) return;
  selectedChannelId = channelId;
  $('detailTitle').textContent = channel.title;
  $('detailHandle').textContent = channel.handle || channel.channelId;
  $('detailDate').textContent = `تاريخ الإضافة: ${formatDate(channel.createdAt)}`;
  $('detailUrl').href = channel.url;
  $('detailUrl').textContent = channel.url;
  $('detailNote').value = channel.note || '';
  const src = imageSource(channel);
  if (src) $('detailImage').src = src;
  else $('detailImage').removeAttribute('src');
  openDialog(dialogs.detailDialog);
}

async function saveNote() {
  if (!selectedChannelId) return;
  const channel = channels.find((item) => item.channelId === selectedChannelId);
  if (!channel) return;
  channel.note = $('detailNote').value.trim();
  await storeRequest('readwrite', 'put', channel);
  await loadChannels();
  notify('تم حفظ ملاحظتك.');
}

async function deleteSelectedChannel() {
  if (!selectedChannelId) return;
  const channel = channels.find((item) => item.channelId === selectedChannelId);
  if (!channel || !confirm(`هل تريد حذف قناة «${channel.title}» من مكتبتك؟`)) return;
  await storeRequest('readwrite', 'delete', selectedChannelId);
  closeDialog(dialogs.detailDialog);
  selectedChannelId = null;
  await loadChannels();
  notify('تم حذف القناة من مكتبتك.');
}

function blobToDataUrl(blob) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result);
    reader.onerror = () => reject(new Error('تعذرت قراءة إحدى الصور أثناء النسخ الاحتياطي.'));
    reader.readAsDataURL(blob);
  });
}
function dataUrlToBlob(dataUrl) {
  const match = /^data:(image\/[\w.+-]+);base64,([\s\S]+)$/.exec(dataUrl || '');
  if (!match) throw new Error('ملف النسخة الاحتياطية يحتوي على صورة غير صالحة.');
  const binary = atob(match[2]);
  if (binary.length > 8 * 1024 * 1024) throw new Error('إحدى الصور في النسخة الاحتياطية تتجاوز 8 ميغابايت.');
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return new Blob([bytes], { type: match[1] });
}
function downloadFile(blob, filename) {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url; link.download = filename; document.body.appendChild(link); link.click(); link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1500);
}

async function exportBackup() {
  const button = $('exportBtn');
  button.disabled = true; button.textContent = 'جارٍ تجهيز النسخة…';
  try {
    const records = await storeRequest('readonly', 'getAll');
    const backupChannels = [];
    for (const item of records) {
      backupChannels.push({
        channelId: item.channelId, title: item.title, handle: item.handle, url: item.url,
        createdAt: item.createdAt, note: item.note || '', imageData: item.imageBlob ? await blobToDataUrl(item.imageBlob) : null
      });
    }
    const backup = { format: 'CHANBOX_BACKUP', version: 1, exportedAt: new Date().toISOString(), channels: backupChannels };
    const blob = new Blob([JSON.stringify(backup)], { type: 'application/json' });
    downloadFile(blob, `chanbox-backup-${new Date().toISOString().slice(0,10)}.json`);
    $('backupMessage').textContent = `تم تصدير ${records.length} قناة مع صورها.`;
    $('backupMessage').classList.remove('hidden');
  } catch (error) { notify(error.message || 'تعذر إنشاء النسخة الاحتياطية.', 'error'); }
  finally { button.disabled = false; button.textContent = '⇩ تصدير نسخة احتياطية'; }
}

async function importBackup(file) {
  if (!file) return;
  try {
    if (file.size > 80 * 1024 * 1024) throw new Error('حجم النسخة أكبر من الحد المسموح (80 ميغابايت).');
    const backup = JSON.parse(await file.text());
    if (backup?.format !== 'CHANBOX_BACKUP' || backup?.version !== 1 || !Array.isArray(backup.channels)) {
      throw new Error('هذا الملف ليس نسخة CHANBOX احتياطية صالحة.');
    }
    if (backup.channels.length > 5000) throw new Error('النسخة تحتوي على عدد قنوات غير مدعوم.');
    let imported = 0;
    for (const item of backup.channels) {
      if (!item.channelId || !/^UC[\w-]{22}$/.test(item.channelId) || !item.title || !/^https:\/\/www\.youtube\.com\//.test(item.url || '')) continue;
      const existing = await storeRequest('readonly', 'get', item.channelId);
      const record = {
        channelId: item.channelId, title: String(item.title).slice(0, 200),
        handle: String(item.handle || item.channelId).slice(0, 120), url: item.url,
        createdAt: Number.isFinite(item.createdAt) ? item.createdAt : Date.now(),
        note: String(item.note || '').slice(0, 240), imageBlob: item.imageData ? dataUrlToBlob(item.imageData) : null
      };
      if (!existing) { await storeRequest('readwrite', 'put', record); imported++; }
    }
    await loadChannels();
    $('backupMessage').textContent = `اكتملت الاستعادة: أُضيفت ${imported} قناة جديدة. القنوات الموجودة لم تتغير.`;
    $('backupMessage').classList.remove('hidden');
    notify('تمت استعادة النسخة الاحتياطية بنجاح.');
  } catch (error) { notify(error.message || 'تعذرت استعادة النسخة.', 'error'); }
  finally { $('importFile').value = ''; }
}

async function clearAllChannels() {
  if (!channels.length) { notify('المكتبة فارغة بالفعل.'); return; }
  if (!confirm(`سيتم حذف جميع القنوات (${channels.length}) وصورها من هذا الجهاز. تأكد من وجود نسخة احتياطية. هل تتابع؟`)) return;
  if (!confirm('تأكيد أخير: لا يمكن التراجع عن الحذف دون نسخة احتياطية.')) return;
  await new Promise((resolve, reject) => {
    const tx = db.transaction(STORE, 'readwrite');
    tx.objectStore(STORE).clear();
    tx.oncomplete = resolve; tx.onerror = () => reject(tx.error);
  });
  await loadChannels();
  $('backupMessage').textContent = 'تم حذف جميع القنوات من هذا الجهاز.';
  $('backupMessage').classList.remove('hidden');
  notify('تم إفراغ المكتبة.');
}

function bindEvents() {
  ['mainAdd','sideAdd','mobileAdd','emptyAdd'].forEach((id) => $(id).addEventListener('click', openAddDialog));
  ['settingsBtn','topSettings','mobileSettings','openSettingsFromAdd'].forEach((id) => $(id).addEventListener('click', () => {
    if (dialogs.addDialog.open) closeDialog(dialogs.addDialog);
    openSettingsDialog();
  }));
  $('fetchChannelBtn').addEventListener('click', fetchChannel);
  $('saveChannelBtn').addEventListener('click', savePendingChannel);
  $('cancelAdd').addEventListener('click', () => closeDialog(dialogs.addDialog));
  $('pasteBtn').addEventListener('click', async () => {
    try { $('channelUrl').value = await navigator.clipboard.readText(); $('channelUrl').focus(); }
    catch { notify('تعذر الوصول إلى الحافظة. الصق الرابط بالضغط المطوّل داخل الحقل.'); }
  });
  $('channelUrl').addEventListener('keydown', (event) => { if (event.key === 'Enter') { event.preventDefault(); fetchChannel(); } });
  $('customImage').addEventListener('change', async (event) => {
    const file = event.target.files?.[0];
    if (!file || !pendingChannel) return;
    if (!file.type.startsWith('image/') || file.size > 8 * 1024 * 1024) { showError('اختر صورة صالحة لا يتجاوز حجمها 8 ميغابايت.'); event.target.value = ''; return; }
    pendingChannel.imageBlob = file;
    if (previewObjectUrl) URL.revokeObjectURL(previewObjectUrl);
    previewObjectUrl = URL.createObjectURL(file);
    $('previewImage').src = previewObjectUrl;
    $('saveChannelBtn').disabled = false;
    clearError();
  });
  $('searchInput').addEventListener('input', renderLibrary);
  $('sortSelect').addEventListener('change', renderLibrary);
  $('channelGrid').addEventListener('click', (event) => {
    const card = event.target.closest('.channel-card');
    if (!card) return;
    openDetails(card.dataset.id);
  });
  $('channelGrid').addEventListener('keydown', (event) => {
    if ((event.key === 'Enter' || event.key === ' ') && event.target.classList.contains('channel-card')) { event.preventDefault(); openDetails(event.target.dataset.id); }
  });
  $('closeDetail').addEventListener('click', () => { saveNote().finally(() => closeDialog(dialogs.detailDialog)); });
  $('detailNote').addEventListener('change', saveNote);
  $('deleteChannelBtn').addEventListener('click', deleteSelectedChannel);
  $('openChannelBtn').addEventListener('click', () => {
    const channel = channels.find((item) => item.channelId === selectedChannelId);
    if (channel) window.open(channel.url, '_blank', 'noopener,noreferrer');
  });
  $('copyLinkBtn').addEventListener('click', async () => {
    const channel = channels.find((item) => item.channelId === selectedChannelId);
    if (!channel) return;
    try { await navigator.clipboard.writeText(channel.url); notify('تم نسخ رابط القناة.'); }
    catch { notify('تعذر النسخ تلقائياً. اضغط مطولاً على الرابط لنسخه.'); }
  });
  $('toggleApiKey').addEventListener('click', () => { $('apiKeyInput').type = $('apiKeyInput').type === 'password' ? 'text' : 'password'; });
  $('saveSettingsBtn').addEventListener('click', () => {
    const key = $('apiKeyInput').value.trim();
    if (key) localStorage.setItem('chanbox_api_key', key); else localStorage.removeItem('chanbox_api_key');
    $('apiSavedMessage').classList.remove('hidden');
    $('apiNotice').classList.toggle('hidden', Boolean(key));
    notify('تم حفظ الإعدادات محلياً.');
  });
  $('exportBtn').addEventListener('click', exportBackup);
  $('importBtn').addEventListener('click', () => $('importFile').click());
  $('importFile').addEventListener('change', (event) => importBackup(event.target.files?.[0]));
  $('clearAllBtn').addEventListener('click', clearAllChannels);
  document.querySelectorAll('[data-view="library"]').forEach((button) => button.addEventListener('click', () => {
    $('searchInput').focus({ preventScroll: true });
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }));
  window.addEventListener('online', updateOnlineState);
  window.addEventListener('offline', updateOnlineState);
  window.addEventListener('beforeinstallprompt', (event) => { event.preventDefault(); installPrompt = event; });
}

function updateOnlineState() {
  const state = $('onlineState');
  if (!navigator.onLine) { state.innerHTML = '<span class="status-dot" style="background:#e4ad63;box-shadow:none"></span><span>وضع عدم الاتصال</span>'; }
  else { state.innerHTML = '<span class="status-dot"></span><span>محلياً على جهازك</span>'; }
}

async function init() {
  bindEvents();
  if (navigator.storage?.persist) { try { await navigator.storage.persist(); } catch { /* التخزين يعمل حتى إن لم يمنح المتصفح الإذن الدائم. */ } }
  updateOnlineState();
  try {
    db = await openDB();
    await loadChannels();
  } catch (error) {
    notify(error.message || 'تعذر تشغيل التخزين المحلي.');
    $('emptyState').querySelector('p').textContent = 'تعذر فتح قاعدة البيانات المحلية في هذا المتصفح.';
  }
  if ('serviceWorker' in navigator && location.protocol.startsWith('http')) {
    navigator.serviceWorker.register('./sw.js').catch(() => {});
  }
}

document.addEventListener('DOMContentLoaded', init);
