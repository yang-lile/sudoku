'use strict';
const LEVELS = ['超纲', '入门', '初级', '中级', '高级', '专家', '大师'];
const ORDER = [1, 2, 3, 4, 5, 6, 0]; // 由易到难
const FAMILIES = ['标准', '对角线', '窗口', '中心点', '星形', '百分号', '锯齿', '杀手', '随机摆放',
  '无马', '无王', '非连续', '奇偶', '黑白点', 'XV', '不等号', '温度计', '箭头', '耳语线', '连号线', '三明治', '小杀手'];
const RANDOM = 8;
const KINDS = ['无解', '唯一解', '2–100 个解', '超过 100 个解'];
const TECHS = ['', '多余候选数', '排除法', '唯一余数', '区块排除', '显性数对', '隐性数对', '显性三数组', '隐性三数组',
  '显性四数组', '隐性四数组', 'X-Wing', '剑鱼', '水母', 'XY-Wing', 'XYZ-Wing', '唯一矩形', '全双值格', '单数链',
  'XY 链', '交替推理链', '强制链', '笼子组合', '45 法则', '笼子排列', '虚拟笼子', '矛盾网', '格网', '区域网', '嵌套网',
  '规则排除'];
const $ = (id) => document.getElementById(id);
const fmt = (n) => Number(n).toLocaleString('zh-CN');
const pct = (a, b) => {
  if (!b || !a) return '0%';
  const p = a / b * 100;
  return p < 0.01 ? '<0.01%' : p.toFixed(p < 1 ? 2 : 1) + '%';
};
const clock = (s) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
const sum = (a) => a.reduce((x, y) => x + y, 0);

// 所有文本都经 textContent 写入，署名不会被当成 HTML
function el(tag, props = {}, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) k === 'style' ? Object.assign(e.style, v) : e[k] = v;
  e.append(...kids);
  return e;
}
function svg(tag, attrs = {}, text) {
  const e = document.createElementNS('http://www.w3.org/2000/svg', tag);
  for (const [k, v] of Object.entries(attrs)) k === 'fill' && v.startsWith('var') ? e.style.fill = v : e.setAttribute(k, v);
  if (text !== undefined) e.textContent = text;
  return e;
}

const tip = $('tip');
document.addEventListener('pointermove', (ev) => {
  const t = ev.target.closest?.('[data-tip]');
  tip.hidden = !t;
  if (!t) return;
  tip.textContent = t.dataset.tip;
  tip.style.left = Math.min(ev.clientX + 14, innerWidth - tip.offsetWidth - 8) + 'px';
  tip.style.top = Math.min(ev.clientY + 14, innerHeight - tip.offsetHeight - 8) + 'px';
});

function serialLink(s) {
  return el('button', { className: 'link', textContent: s, onclick: () => lookup(s, true) });
}

function bars(id, rows, total) {
  const max = Math.max(1, ...rows.map((r) => r.value));
  $(id).replaceChildren(...rows.map((r) => {
    const row = el('div', { className: 'bar' },
      el('span', { textContent: r.label }),
      el('div', { className: 'track' }, el('div', { className: 'fill', style: { width: r.value / max * 100 + '%', background: r.color } })),
      el('span', { className: 'val' }, el('span', { className: 'count', textContent: fmt(r.value) + ' · ' }), pct(r.value, total)));
    row.dataset.tip = `${r.label}\n${fmt(r.value)} 个，占 ${pct(r.value, total)}`;
    return row;
  }));
}

// 百分比堆叠柱：每列一个提示数
function stacked(id, table, series, unit) {
  const cols = table.map((v, k) => ({ k, v, n: sum(v) })).filter((c) => c.n > 0);
  if (!cols.length) return;
  const lo = cols[0].k, hi = cols.at(-1).k, W = 900, H = 240, L = 40, B = 34, T = 8;
  const cw = (W - L) / (hi - lo + 1), ph = H - B - T;
  const s = svg('svg', { viewBox: `0 0 ${W} ${H}`, role: 'img', 'aria-label': `按${unit}的占比，数据见下方表格` });
  for (const g of [0, 25, 50, 75, 100]) {
    const y = T + ph * (1 - g / 100);
    s.append(svg('line', { x1: L, x2: W, y1: y, y2: y, style: `stroke:var(${g ? '--line' : '--axis'})` }),
      svg('text', { x: L - 6, y: y + 4, 'text-anchor': 'end' }, g + '%'));
  }
  for (const c of cols) {
    const x = L + (c.k - lo) * cw, w = Math.min(cw - 2, 28), bx = x + (cw - w) / 2;
    let y = T + ph;
    const lines = [`${c.k} 个${unit}（共 ${fmt(c.n)}）`];
    for (const se of series) {
      const v = se.get(c.v), h = v / c.n * ph;
      if (h > 0) {
        y -= h;
        s.append(svg('rect', { x: bx, y, width: w, height: Math.max(h - (h > 3 ? 1.5 : 0), 0.5), rx: h > 6 ? 2 : 0, fill: se.color }));
      }
      lines.push(`${se.label}：${pct(v, c.n)}`);
    }
    s.append(svg('text', { x: x + cw / 2, y: H - B + 16, 'text-anchor': 'middle' }, c.k));
    const hit = svg('rect', { class: 'hit', x, y: T, width: cw, height: ph });
    hit.dataset.tip = lines.join('\n');
    s.append(hit);
  }
  s.append(svg('text', { x: L + (W - L) / 2, y: H - 2, 'text-anchor': 'middle' }, unit + '个数'));
  const legend = el('div', { className: 'legend' }, ...series.map((se) => el('span', {}, el('i', { style: { background: se.color } }), se.label)));
  const box = $(id), open = box.querySelector('details')?.open ?? false;
  const t = el('table', {}, el('tr', {}, el('th', { textContent: unit }), ...series.map((se) => el('th', { className: 'n', textContent: se.label })), el('th', { className: 'n', textContent: '合计' })),
    ...cols.map((c) => el('tr', {}, el('td', { textContent: c.k }), ...series.map((se) => el('td', { className: 'n', textContent: fmt(se.get(c.v)) })), el('td', { className: 'n', textContent: fmt(c.n) }))));
  box.replaceChildren(legend, s, el('details', { open }, el('summary', { textContent: '查看数据表' }), el('div', { className: 'scroll' }, t)));
}

function table(id, head, rows, empty) {
  const row = (tag, cells) => el('tr', {}, ...cells.map((c) => el(tag, {}, c)));
  $(id).replaceChildren(...(rows.length ? [row('th', head), ...rows.map((r) => row('td', r))] : [row('td', [empty])]));
}

let dailyKey = '';
function render(d) {
  const st = d.stats;
  $('scanned').textContent = fmt(st.scanned);
  $('progress').textContent = `编号空间共 ${fmt(d.total)} 个`;
  $('rate').textContent = d.rate ? d.rate.toFixed(0) : '—';
  $('signCount').textContent = fmt(d.signStorage.used);
  $('signCap').textContent = `上限 ${fmt(d.signStorage.capacity)}`;
  $('date').textContent = d.date;
  if (dailyKey !== d.date) {
    dailyKey = d.date;
    $('daily').replaceChildren(...d.daily.map((s) => el('button', { className: 'seed', onclick: () => lookup(s.serial, true) },
      el('span', { textContent: `${FAMILIES[s.family]} · ${LEVELS[s.level]}` }), el('b', { textContent: s.serial }))));
  }
  bars('levels', ORDER.map((l) => ({ label: LEVELS[l], value: st.levels[l], color: `var(--l${l})` })), st.scanned);
  stacked('givens', st.byGivens, ORDER.map((l) => ({ label: LEVELS[l], color: `var(--l${l})`, get: (v) => v[l] })), '提示数');
  bars('techs', st.hardest.map((v, i) => ({ label: TECHS[i], value: v, color: 'var(--s1)' })).filter((r) => r.value).sort((a, b) => b.value - a.value), st.scanned);
  const kindColor = ['var(--s1)', 'var(--s2)', 'var(--s3)', 'var(--s3)'];
  bars('kinds', KINDS.map((label, i) => ({ label, value: st.kinds[i], color: kindColor[i] })), sum(st.kinds));
  stacked('clues', st.byClues, [
    { label: '无解', color: kindColor[0], get: (v) => v[0] },
    { label: '唯一解', color: kindColor[1], get: (v) => v[1] },
    { label: '多解', color: kindColor[2], get: (v) => v[2] + v[3] },
  ], '数字');
  table('recent', ['序列号', '难度', '提示数'], (d.recent || []).map((r) => [serialLink(r.serial), LEVELS[r.level], String(r.givens)]), '还没有数据');
  table('random', ['序列号', '数字', '解的个数'], (d.random || []).map((r) => [serialLink(r.serial), String(r.clues), r.solutions === 0 ? '无解' : r.solutions > 100 ? '超过 100' : String(r.solutions)]), '还没有数据');
  table('signs', ['署名', '序列号', '用时', '时间'], d.signs.map((s) => [s.name, serialLink(s.serial), clock(s.seconds) + (s.hints ? '（用了提示）' : ''), new Date(s.at * 1000).toLocaleString('zh-CN')]), '还没有人署名');
}

function inExtra(f, c) {
  const r = Math.floor(c / 9), k = c % 9, in3 = (x, a) => x >= a && x < a + 3;
  if (f === 1) return r === k || r + k === 8;
  if (f === 2) return (in3(r, 1) || in3(r, 5)) && (in3(k, 1) || in3(k, 5));
  if (f === 3) return r % 3 === 1 && k % 3 === 1;
  if (f === 4) return [13, 20, 24, 37, 40, 43, 56, 60, 67].includes(c);
  if (f === 5) return r + k === 8 || (in3(r, 1) && in3(k, 1)) || (in3(r, 5) && in3(k, 5));
  return false;
}

// 规则清单（与 sudoku_core.h 的 SDK_R_* 一致）：从 layout[162] 起，每条为 种类, n, a, b, n 个格
const R = { ODD: 4, EVEN: 5, WHITE: 6, BLACK: 7, X: 8, V: 9, LESS: 10, THERMO: 11, ARROW: 12, WHISPER: 13, RENBAN: 14, SANDWICH: 15, LITTLE: 16 };
function ruleItems(p) {
  const out = [], l = p.layout || [];
  for (let at = 162; at + 4 <= l.length && l[at] > 0 && l[at] < 17;) {
    const n = l[at + 1];
    out.push({ kind: l[at], a: l[at + 2], cells: l.slice(at + 4, at + 4 + n) });
    at += 4 + n;
  }
  return p.family > RANDOM ? out : [];
}

// 规则元素：线和形状画在数字之下，边上的标记画在网格线之上；颜色一律用中性灰
function drawRules(s, items, C, under) {
  const ctr = (c) => [(c % 9 + 0.5) * C, (Math.floor(c / 9) + 0.5) * C];
  const poly = (cells, w, op) => s.append(svg('polyline', { points: cells.map((c) => ctr(c).join(',')).join(' '),
    style: `fill:none;stroke:var(--ink);stroke-opacity:${op};stroke-width:${w};stroke-linecap:round;stroke-linejoin:round` }));
  for (const it of items) {
    const [x, y] = ctr(it.cells[0] ?? 0);
    if (under) {
      if (it.kind === R.ODD) s.append(svg('circle', { cx: x, cy: y, r: C * 0.4, style: 'fill:var(--ink);fill-opacity:.1' }));
      if (it.kind === R.EVEN) s.append(svg('rect', { x: x - C * 0.4, y: y - C * 0.4, width: C * 0.8, height: C * 0.8, rx: 3, style: 'fill:var(--ink);fill-opacity:.1' }));
      if (it.kind === R.THERMO) { poly(it.cells, C * 0.28, 0.16); s.append(svg('circle', { cx: x, cy: y, r: C * 0.36, style: 'fill:var(--ink);fill-opacity:.16' })); }
      if (it.kind === R.RENBAN) poly(it.cells, C * 0.4, 0.11);
      if (it.kind === R.WHISPER) poly(it.cells, C * 0.13, 0.42);
      if (it.kind === R.ARROW) {
        s.append(svg('circle', { cx: x, cy: y, r: C * 0.4, style: 'fill:none;stroke:var(--ink);stroke-opacity:.5;stroke-width:1.5' }));
        const pts = it.cells.slice(1).map(ctr), [ax, ay] = pts.length > 1 ? pts[pts.length - 2] : [x, y], [bx, by] = pts[pts.length - 1];
        const d = Math.hypot(pts[0][0] - x, pts[0][1] - y), sx = x + (pts[0][0] - x) / d * C * 0.4, sy = y + (pts[0][1] - y) / d * C * 0.4;
        const u = [(bx - ax) / Math.hypot(bx - ax, by - ay), (by - ay) / Math.hypot(bx - ax, by - ay)], h = C * 0.16;
        s.append(svg('polyline', { points: [[sx, sy], ...pts].map((q) => q.join(',')).join(' '), style: 'fill:none;stroke:var(--ink);stroke-opacity:.5;stroke-width:1.5;stroke-linejoin:round' }));
        s.append(svg('polyline', { points: `${bx - u[0] * h - u[1] * h * 0.8},${by - u[1] * h + u[0] * h * 0.8} ${bx},${by} ${bx - u[0] * h + u[1] * h * 0.8},${by - u[1] * h - u[0] * h * 0.8}`, style: 'fill:none;stroke:var(--ink);stroke-opacity:.5;stroke-width:1.5' }));
      }
      continue;
    }
    if (it.cells.length === 2 && it.kind >= R.WHITE && it.kind <= R.LESS) {
      const [bx, by] = ctr(it.cells[1]), mx = (x + bx) / 2, my = (y + by) / 2;
      if (it.kind === R.WHITE || it.kind === R.BLACK) s.append(svg('circle', { cx: mx, cy: my, r: C * 0.11, style: `fill:var(${it.kind === R.BLACK ? '--ink' : '--surface'});stroke:var(--ink);stroke-width:1` }));
      if (it.kind === R.X || it.kind === R.V) {
        s.append(svg('rect', { x: mx - C * 0.16, y: my - C * 0.2, width: C * 0.32, height: C * 0.4, rx: 2, style: 'fill:var(--surface)' }));
        s.append(svg('text', { x: mx, y: my, class: 'mark' }, it.kind === R.X ? 'X' : 'V'));
      }
      if (it.kind === R.LESS) {
        const ux = (bx - x) / C, uy = (by - y) / C, w = C * 0.09, h = C * 0.13;
        s.append(svg('polyline', { points: `${mx + ux * w - uy * h},${my + uy * w + ux * h} ${mx - ux * w},${my - uy * w} ${mx + ux * w + uy * h},${my + uy * w - ux * h}`,
          style: 'fill:none;stroke:var(--ink);stroke-width:1.6;stroke-linecap:round;stroke-linejoin:round' }));
      }
    }
    if (it.kind === R.SANDWICH) {
      const row = Math.floor(it.cells[0] / 9) === Math.floor(it.cells[1] / 9);
      s.append(svg('text', { class: 'out', x: row ? -C * 0.4 : (it.cells[0] % 9 + 0.5) * C, y: row ? (Math.floor(it.cells[0] / 9) + 0.5) * C : -C * 0.4 }, it.a));
    }
    if (it.kind === R.LITTLE && it.cells.length > 1) {
      const dr = Math.floor(it.cells[1] / 9) - Math.floor(it.cells[0] / 9), dc = it.cells[1] % 9 - it.cells[0] % 9;
      const px = x - dc * C * 0.95, py = y - dr * C * 0.95, u = [dc / Math.SQRT2, dr / Math.SQRT2];
      s.append(svg('text', { class: 'out', x: px - u[0] * C * 0.12, y: py - u[1] * C * 0.12 }, it.a));
      s.append(svg('line', { x1: px + u[0] * C * 0.28, y1: py + u[1] * C * 0.28, x2: px + u[0] * C * 0.5, y2: py + u[1] * C * 0.5, style: 'stroke:var(--ink2);stroke-width:1.2' }));
    }
  }
}

function board(p) {
  const C = 36, items = ruleItems(p), m = items.some((it) => it.kind >= R.SANDWICH) ? C * 0.8 : 2;
  const s = svg('svg', { viewBox: `${-m} ${-m} ${C * 9 + 2 * m} ${C * 9 + 2 * m}`, class: 'board', role: 'img', 'aria-label': '题面 ' + p.grid });
  drawRules(s, items, C, true);
  const box = (c) => p.family === 6 ? p.layout[c] : Math.floor(c / 27) * 3 + Math.floor(c % 9 / 3);
  const lines = [], seen = new Set();
  for (let c = 0; c < 81; c++) {
    const x = c % 9 * C, y = Math.floor(c / 9) * C;
    if (inExtra(p.family, c)) s.append(svg('rect', { x, y, width: C, height: C, fill: 'var(--s1)', 'fill-opacity': 0.15 }));
    if (p.grid[c] !== '0') s.append(svg('text', { x: x + C / 2, y: y + C / 2 + 1 }, p.grid[c]));
    for (const [n, x1, y1, x2, y2, edge] of [[c + 1, x + C, y, x + C, y + C, c % 9 === 8], [c + 9, x, y + C, x + C, y + C, c > 71]]) {
      if (edge) continue;
      const thick = box(c) !== box(n);
      lines.push([thick, svg('line', { x1, y1, x2, y2, style: `stroke:var(${thick ? '--ink' : '--axis'});stroke-width:${thick ? 2 : 1}` })]);
    }
    if (p.family === 7) {
      const id = p.layout[c], same = (n, ok) => ok && p.layout[n] === id, i = 3;
      const l = same(c - 1, c % 9 > 0) ? 0 : i, r = same(c + 1, c % 9 < 8) ? 0 : i, t = same(c - 9, c > 8) ? 0 : i, b = same(c + 9, c < 72) ? 0 : i;
      const dash = (x1, y1, x2, y2) => s.append(svg('line', { x1, y1, x2, y2, style: 'stroke:var(--ink2);stroke-dasharray:3 2' }));
      if (l) dash(x + i, y + t, x + i, y + C - b);
      if (r) dash(x + C - i, y + t, x + C - i, y + C - b);
      if (t) dash(x + l, y + i, x + C - r, y + i);
      if (b) dash(x + l, y + C - i, x + C - r, y + C - i);
      if (!seen.has(id)) { seen.add(id); s.append(svg('text', { class: 'sum', x: x + 5, y: y + 5 }, p.layout[81 + id])); }
    }
  }
  lines.sort((a, b) => a[0] - b[0]).forEach((l) => s.append(l[1]));
  s.append(svg('rect', { x: 0, y: 0, width: C * 9, height: C * 9, style: 'fill:none;stroke:var(--ink);stroke-width:2' }));
  drawRules(s, items, C, false);
  return s;
}

async function lookup(serial, scroll) {
  $('serial').value = serial;
  const box = $('puzzle');
  try {
    const res = await fetch('/api/puzzle/' + encodeURIComponent(serial));
    const p = await res.json();
    if (!res.ok) throw new Error(p.error);
    const rows = [['序列号', p.serial], ['编号', fmt(p.number)], ['玩法', FAMILIES[p.family]], ['提示数', String(p.givens)],
      ['解的个数', p.solutions === 0 ? '无解' : p.solutions > 100 ? '超过 100 个' : p.solutions === 1 ? '唯一解' : p.solutions + ' 个']];
    if (p.solutions === 1) rows.push(['难度', LEVELS[p.level]]);
    if (p.level > 0) rows.push(['最难技巧', TECHS[p.hardest]], ['难度分', fmt(p.score)]);
    if (p.family !== RANDOM) rows.push(['首解署名', p.sign ? (p.sign.removed ? '（已移除）' : `${p.sign.name}，${clock(p.sign.seconds)}`) : '还没有人署名']);
    box.replaceChildren(el('div', { className: 'lookup' }, board(p),
      el('dl', {}, ...rows.flatMap(([k, v]) => [el('dt', { textContent: k }), el('dd', { textContent: v })]))));
  } catch (e) {
    box.replaceChildren(el('p', { textContent: '查询失败：' + e.message }));
  }
  if (scroll) $('lookup').scrollIntoView({ behavior: 'smooth' });
}
$('lookup').addEventListener('submit', (ev) => {
  ev.preventDefault();
  if ($('serial').value.trim()) lookup($('serial').value.trim());
});

async function poll() {
  if (!document.hidden) {
    try {
      const res = await fetch('/api/summary');
      if (!res.ok) throw new Error(res.status);
      render(await res.json());
      $('status').textContent = '实时更新中';
    } catch (e) {
      $('status').textContent = '连接中断，正在重试…';
    }
  }
  setTimeout(poll, 2000);
}
poll();
