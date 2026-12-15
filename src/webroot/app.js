'use strict';

const byId = id => document.getElementById(id);
const reportPath = '/data/adb/modules/tb322fc_health/report.sh';

let records = [];
let samples = [];
let limit = 20;
let requestId = 0;

function readReport(exportFile = false, rating = {}) {
  const { score, provisional, confidence } = rating;
  const points = Number.isInteger(score) && score >= 0 && score <= 100 ? (provisional ? 'partial-' : '') + score : 'NA';
  const deep = byId('deepScan').checked;
  const quality = Number.isInteger(confidence) && confidence >= 0 && confidence <= 100 ? confidence : 'NA';
  const args = (exportFile ? 'export ' + points : 'view') +
    (byId('useBuild').checked ? ' build' : ' basic') + (deep ? ' deep' : ' standard') +
    (exportFile ? ' ' + quality : '');
  const command = 'if [ -x /data/adb/ksu/bin/busybox ]; then ASH_STANDALONE=1 /data/adb/ksu/bin/busybox sh ' +
    reportPath + ' ' + args + '; else sh ' + reportPath + ' ' + args + '; fi';
  return new Promise((resolve, reject) => {
    if (!window.ksu || typeof window.ksu.exec !== 'function') {
      reject(new Error('Hãy mở WebUI từ trình quản lý root trên máy.'));
      return;
    }
    const callback = 'healthResult_' + (++requestId);
    const timer = setTimeout(() => {
      delete window[callback];
      reject(new Error(exportFile ? 'Chưa nhận được kết quả. Hãy kiểm tra Download.' : 'Quá thời gian đọc dữ liệu. Hãy thử lại.'));
    }, 40000);
    window[callback] = (code, stdout) => {
      clearTimeout(timer);
      delete window[callback];
      if (Number(code) === 0 && stdout) {
        resolve(stdout);
        return;
      }
      const errors = {
        2: 'Không xác định được người dùng Android hiện tại.',
        3: 'Không thể tạo tệp trong Download. Hãy mở khóa máy và kiểm tra quyền ghi.',
        4: 'Chưa ghi được báo cáo đầy đủ. Hãy kiểm tra dung lượng trống.'
      };
      reject(new Error(exportFile ? errors[code] || 'Xuất log thất bại.' : 'Không đọc được module. Hãy kiểm tra cài đặt và khởi động lại.'));
    };
    try {
      window.ksu.exec(command, '{}', callback);
    } catch {
      window[callback](1);
    }
  });
}

function element(tag, text, className) {
  const node = document.createElement(tag);
  node.textContent = text;
  if (className) node.className = className;
  return node;
}

function fields(line) {
  const result = Object.create(null);
  for (const match of line.matchAll(/(?:^|\s)([\w]+)=(.*?)(?=\s[\w]+=|$)/g)) {
    result[match[1]] = match[2].trim();
  }
  return result;
}

function parseLog(line) {
  const match = line.match(/^(\d{4}-(\d\d)-(\d\d)T(\d\d:\d\d):\d\d\S*) (BOOT|SAMPLE|FEATURES)\b/);
  if (!match) return null;
  const warnings = [];
  if (line.includes(' WARN_REBOOT ')) warnings.push('Khởi động bất thường');
  if (line.includes(' WARN_THERMAL ')) warnings.push('Giới hạn nhiệt cao');
  if (line.includes(' CHECK_DMESG ')) warnings.push('Có dòng lỗi kernel');
  if (line.includes(' CHECK_HARDWARE ')) warnings.push('Có lỗi USB, Wi-Fi hoặc nhiệt');
  if (line.includes(' WARN_STORAGE ')) warnings.push('Kiểm tra phân vùng dữ liệu');
  if (line.includes(' WARN_BATTERY ')) warnings.push('Kiểm tra tình trạng pin');
  const data = fields(line);
  if (data.suspend_ms_state === 'invalid') warnings.push('Đã loại thời lượng ngủ bất hợp lý');
  const events = match[5] === 'SAMPLE' ? parseSources(data).filter(item => item.events.length) : [];
  return { line, time: match[3] + '/' + match[2] + ' ' + match[4], type: match[5], warnings, data, events };
}

function value(input, unit = '') {
  return !input || input === 'NA' ? '—' : input + unit;
}

const charts = {
  battery_C: ['Nhiệt độ pin', ' °C'],
  cpu_C: ['Nhiệt CPU cao nhất', ' °C'],
  gpu_C: ['Nhiệt GPU cao nhất', ' °C'],
  soc_C: ['Nhiệt SoC cao nhất', ' °C'],
  battery: ['Mức pin', '%'],
  mem_available_MiB: ['RAM khả dụng', ' MiB'],
  swap_used_MiB: ['Swap đã dùng', ' MiB'],
  volts: ['Điện áp pin', ' V'],
  gpu_MHz: ['Xung GPU', ' MHz'],
  gpu_load_pct: ['Tải GPU', '%'],
  psi_cpu: ['Chờ CPU', '%'],
  psi_memory: ['Chờ RAM', '%'],
  psi_io: ['Chờ I/O', '%'],
  data_free_pct: ['Trống trên /data', '%']
};

function drawChart() {
  if (!samples.length) return;
  const metric = byId('metric').value;
  const [label, unit] = charts[metric];
  const points = samples.slice(-72);
  const values = points.map(sample => Number(sample.data[metric] || NaN));
  const valid = values.filter(Number.isFinite);
  const low = Math.min(...valid);
  const high = Math.max(...valid);
  const range = valid.length ? (low === high ? '' : low + ' – ') + high + unit + ' · ' + valid.length + ' mẫu' : '';
  byId('chartTitle').textContent = label;
  byId('range').textContent = range;
  byId('start').textContent = points[0].time;
  byId('end').textContent = points.length > 1 ? points.at(-1).time : '';
  const canvas = byId('chart');
  byId('chartEmpty').hidden = !!valid.length;
  byId('times').hidden = canvas.hidden = !valid.length;
  if (!valid.length) return;
  canvas.setAttribute('aria-label', label + ' theo thứ tự mẫu, ' + range + ', mẫu cuối ' +
    (Number.isFinite(values.at(-1)) ? values.at(-1) + unit : 'chưa có số đo'));
  const width = canvas.clientWidth, height = canvas.clientHeight;
  if (width < 12 || height <= 24) return;
  const scale = window.devicePixelRatio || 1;
  canvas.width = width * scale;
  canvas.height = height * scale;
  const ctx = canvas.getContext('2d');
  ctx.scale(scale, scale);
  ctx.font = '12px system-ui';
  ctx.textBaseline = 'middle';
  const ticks = high === low ? [String(high)] : [String(high), String(low)];
  const left = Math.ceil(Math.max(...ticks.map(t => ctx.measureText(t).width))) + 12;
  byId('times').style.setProperty('--axis', left + 'px');
  const yAt = v => high === low ? height / 2 : 14 + (high - v) * (height - 28) / (high - low);
  const xAt = i => left + (width - left - 8) * i / Math.max(1, values.length - 1);
  ctx.fillStyle = '#bdd9dc';
  for (const tick of ticks) ctx.fillText(tick, 0, yAt(Number(tick)));
  ctx.fillStyle = '#365962';
  for (let i = 0; i <= 4; i++) ctx.fillRect(left, Math.round(14 + (height - 28) * i / 4), width - left, 1);
  ctx.strokeStyle = ctx.fillStyle = '#74ebc8';
  ctx.lineWidth = 2.5;
  ctx.lineJoin = 'round';
  ctx.beginPath();
  values.forEach((v, i) => {
    if (!Number.isFinite(v)) return;
    if (Number.isFinite(values[i - 1])) ctx.lineTo(xAt(i), yAt(v));
    else ctx.moveTo(xAt(i), yAt(v));
  });
  ctx.stroke();
  values.forEach((v, i) => {
    if (!Number.isFinite(v)) return;
    const latest = i === values.length - 1;
    if (values.length > 16 && Number.isFinite(values[i - 1]) && Number.isFinite(values[i + 1])) return;
    ctx.beginPath();
    ctx.arc(xAt(i), yAt(v), latest ? 4.5 : 3, 0, Math.PI * 2);
    ctx.fill();
    if (latest) {
      ctx.strokeStyle = '#e2fff7';
      ctx.lineWidth = 2;
      ctx.stroke();
    }
  });
}

const sleepPhases = {
  freeze:'Đóng băng tác vụ', prepare:'Chuẩn bị', suspend:'Đưa thiết bị vào ngủ',
  suspend_late:'Ngủ muộn', suspend_noirq:'Ngủ khi tắt ngắt', resume_noirq:'Thức khi tắt ngắt',
  resume_early:'Đánh thức sớm', resume:'Đánh thức thiết bị'
};

function sleepDuration(stats) {
  if (stats.suspend_ms_state === 'invalid') return 'Đã loại số đo sai';
  if (!/^\d+$/.test(stats.suspend_ms)) return '—';
  const ms = Number(stats.suspend_ms);
  if (!Number.isSafeInteger(ms) || ms > (Number(stats.up_s) + 1) * 1000) return 'Đã loại số đo sai';
  if (stats.suspend_ms_state !== 'valid' && !/^\d+$/.test(stats.up_s)) return '—';
  const seconds = Math.floor(ms / 1000);
  return Math.floor(seconds / 3600) + ' giờ ' + Math.floor(seconds / 60 % 60) + ' phút ' + seconds % 60 + ' giây';
}

function sleepRating(current, recent) {
  const stats = current.suspend_ok_fail !== undefined ? current : recent.at(-1)?.data;
  const counts = stats?.suspend_ok_fail;
  if (!/^\d+\/\d+$/.test(counts)) {
    return { passed: null, summary: 'Thiếu bộ đếm', note: 'Không đọc được bộ đếm từ kernel hoặc Android. Mục này chưa tính điểm.' };
  }
  const [ok, failed] = counts.split('/').map(Number);
  const source = {sysfs:'sysfs', debugfs:'debugfs', kernel:'Android / kernel', android:'Android SystemSuspend'}[stats.suspend_source];
  const detail = [source || 'Mẫu trong log', stats.suspend_source === 'android' ? 'từ khi dịch vụ chạy' : 'từ khi khởi động'];
  if (sleepDuration(stats) !== '—') detail.push(sleepDuration(stats));
  if (!ok && !failed) {
    detail.push('Hãy rút sạc, tắt màn hình vài phút rồi bấm Kiểm tra lại.');
    return { passed: null, summary: 'Chưa có lần ngủ', note: detail.join(' · ') };
  }
  const summary = ok + ' thành công, ' + failed + ' thất bại';
  const ratio = ok / (ok + failed);
  return { passed: failed === 0, ratio, summary, note: [summary, (ratio * 100).toFixed(1) + '% thành công', ...detail].join(' · ') };
}

function stabilityGroups(boot, windowSamples, current) {
  const groups = [];
  function add(name, weight, passed, note, ratio = passed ? 1 : 0) {
    groups.push({ name, weight, passed, note, points:Math.round(weight * ratio * 10) / 10 });
  }

  const reason = boot?.data.reason;
  const abnormal = boot?.line.includes(' WARN_REBOOT ') || /watchdog|kernel_panic/i.test(reason);
  const knownBoot = reason && !/^(NA|unknown)$/i.test(reason);
  add('Khởi động', 20, (abnormal || knownBoot) ? !abnormal : null,
    abnormal ? 'Có watchdog hoặc kernel panic ở lần khởi động trước' : value(reason));

  // The same message may remain in dmesg for many samples.
  const buffers = windowSamples.map(item => item.data.errors_mod_gpu_io_kernel)
    .filter(counts => /^\d+\/\d+\/\d+\/\d+$/.test(counts))
    .map(counts => counts.split('/').map(Number));
  const fallback = windowSamples.filter(item => item.data.src_kernel?.startsWith('ok/'));
  const categories = [['Kernel', 25, 3, 'kernel'], ['Lưu trữ I/O', 15, 2, 'storage'], ['GPU', 10, 1, 'gpu'], ['Module', 10, 0, 'modules']];
  for (const [name, weight, index, key] of categories) {
    const hasError = buffers.some(counts => counts[index] > 0);
    const fallbackError = fallback.some(item => key === 'kernel' ?
      /\/(kernel|panic|oops|kernel_watchdog|hard_lockup|soft_lockup)~/.test(item.data.src_kernel) :
      item.data.src_kernel.includes('/' + key + '~'));
    const note = hasError ? 'Có dòng lỗi trong dmesg' : fallbackError ? 'Có dòng lỗi trong logcat kernel' :
      buffers.length ? 'Chưa thấy dòng lỗi' : 'Thiếu dmesg';
    add(name, weight, hasError || fallbackError ? false : buffers.length ? true : null, note);
  }

  const heat = windowSamples.filter(item => /^[0-6]$/.test(item.data.thermal) || item.line.includes(' WARN_THERMAL '));
  const hot = heat.filter(item => /^[3-6]$/.test(item.data.thermal) || item.line.includes(' WARN_THERMAL '));
  add('Giới hạn nhiệt', 10, heat.length ? !hot.length : null,
    heat.length ? hot.length + '/' + heat.length + ' mẫu ở mức 3 trở lên' : 'Thiếu số đo nhiệt',
    heat.length ? 1 - hot.length / heat.length : 0);

  const sleep = sleepRating(current, windowSamples);
  add('Chế độ ngủ', 10, sleep.passed, sleep.note, sleep.ratio);
  return { groups, validBuffers: buffers.length, sleep };
}

function renderRating(boot, current) {
  const panel = byId('rating');
  panel.hidden = false;
  const recent = samples.slice(-72);
  const { groups, validBuffers, sleep } = stabilityGroups(boot, recent, current);
  byId('sleepStatus').textContent = 'Ngủ · ' + sleep.summary + (sleep.passed === null ? ' · chưa tính điểm' : ' · ' + Math.round(sleep.ratio * 100) / 10 + '/10');
  let available = 0, earned = 0;
  const issues = [];
  const rows = groups.map(group => {
    const label = element('div', group.name);
    label.append(element('p', group.note));
    const row = element('div', '', 'row');
    let result = '—';
    if (group.passed !== null) {
      available += group.weight;
      earned += group.points;
      if (!group.passed) issues.push(group.name);
      result = group.points + '/' + group.weight;
    }
    row.append(label, element('strong', result, group.passed === false ? 'deduction' : ''));
    return row;
  });
  byId('breakdown').replaceChildren(...rows);
  earned = Math.round(earned * 10) / 10;
  const invalidDuration = current.suspend_ms_state === 'invalid' || recent.some(item => item.data.suspend_ms_state === 'invalid');
  const coverage = available - (invalidDuration && sleep.passed !== null ? 5 : 0);
  const confidence = recent.length ? Math.round(coverage * validBuffers / recent.length * Math.min(1, validBuffers / 3)) : 0;
  const ready = validBuffers >= 3 && confidence >= 80;
  const score = validBuffers ? Math.round(earned * 100 / available) : null;
  byId('points').textContent = score ?? '—';
  byId('arc').setAttribute('stroke-dasharray', (score ?? 0) + ' 100');
  byId('coverage').textContent = validBuffers + '/' + recent.length + ' mẫu có dmesg · ' +
    (available ? earned + '/' + available + ' điểm đo được · độ phủ ' + available + '%' : 'Chưa có dữ liệu');
  byId('confidence').textContent = 'Độ tin cậy ' + confidence + '%';
  panel.dataset.state = issues.length ? 'alert' : ready ? 'ok' : 'waiting';
  let verdict = 'Chưa thấy lỗi trong các mục tính điểm';
  if (issues.length) verdict = 'Cần xem lại · ' + issues.join(', ');
  if (!ready) verdict = validBuffers ? 'Tạm tính · ' + verdict :
    (recent.length ? 'Thiếu dmesg để tính tổng' + (issues.length ? ' · ' + issues.join(', ') : '') : 'Đang chờ mẫu đầu tiên');
  byId('verdict').textContent = verdict;
  return { score, provisional: !ready, confidence };
}

function renderDevice(data) {
  const known = text => text && text !== 'NA';
  const join = (...items) => items.filter(known).join(' ');
  const model = join(data.device_model);
  const maker = join(data.device_maker);
  const vendor = join(data.soc_vendor);
  const chip = join(data.soc_model);
  const soc = chip.toLowerCase().startsWith(vendor.toLowerCase()) ? chip : join(vendor, chip || data.mtk_platform);
  const os = known(data.android_release) ? 'Android ' + data.android_release : '';
  const rom = join(data.rom).replace(/_/g, ' ');
  byId('deviceName').textContent = (model.toLowerCase().startsWith(maker.toLowerCase()) ? model : join(maker, model)) || 'Thiết bị Android';
  byId('platform').textContent = [os, rom, soc || data.board].filter(known).join(' · ') || 'Thông tin phần cứng';
  const rows = [
    ['Android / API', [os, data.env_sdk].filter(known).join(' / ')],
    ['ROM', rom], ['Mã bản dựng', data.build_id], ['SoC', soc], ['Nền tảng', data.board],
    ['Kiến trúc', data.env_arch], ['GPU', data.gpu_model], ['Nguồn xung GPU', data.gpu_source],
    ['Nguồn đo pin', data.battery_source], ['Giao diện Wi-Fi', data.wifi_iface],
    ['ZRAM đọc được', data.zram_nodes], ['Thuật toán nén', data.zram_algo]
  ];
  if (known(data.mtk_platform)) rows.push(['Mã MediaTek', data.mtk_platform]);
  byId('deviceRows').replaceChildren(...rows.map(([label, text]) => {
    const row = element('div', '', 'row');
    row.append(element('span', label), element('strong', value(text)));
    return row;
  }));
  byId('device').hidden = false;
}

function renderSummary() {
  byId('summary').hidden = byId('metrics').hidden = !samples.length;
  byId('dashboard').classList.toggle('with-chart', !!samples.length);
  if (!samples.length) return;
  const data = samples.at(-1).data;
  const metrics = [
    ['Pin', data.battery, '%'], ['Nhiệt độ pin', data.battery_C, ' °C'],
    ['RAM khả dụng', data.mem_available_MiB, ' MiB'], ['Module đã nạp', data.modules, '']
  ];
  byId('metrics').replaceChildren(...metrics.map(([key, input, unit]) => {
    const card = document.createElement('article');
    const number = element('strong', value(input));
    if (unit && value(input) !== '—') number.append(element('small', unit));
    card.append(element('span', key), number);
    return card;
  }));
  drawChart();
}

function renderLogs() {
  const filter = byId('filter').value;
  const filtered = records.filter(item => filter === 'all' || filter === item.type ||
    (filter === 'events' && item.events.length) ||
    (filter === 'warnings' && item.warnings.length)).reverse();
  byId('total').textContent = filtered.length + ' bản ghi';
  const entries = byId('entries');
  entries.replaceChildren();
  if (!filtered.length) entries.append(element('p', records.length ?
    'Không có bản ghi phù hợp. Chọn “Tất cả” để xem toàn bộ nhật ký.' : 'Chưa có bản ghi. Hãy kiểm tra lại sau vài phút.'));
  for (const item of filtered.slice(0, limit)) {
    const data = item.data;
    const details = document.createElement('details');
    const summary = document.createElement('summary');
    let title = 'Cấu hình lúc khởi động';
    if (item.type === 'BOOT') title = 'Khởi động · ' + value(data.reason);
    if (item.type === 'SAMPLE') title = 'Pin ' + value(data.battery, '%') + ' · ' +
      value(data.battery_C, ' °C') + ' · Wi-Fi ' + value(data.wifi_state || data.wlan0);
    if (item.events.length) title = [...new Set(item.events.flatMap(s => s.events.map(e => e.label)))].join(' · ');
    summary.append(element('time', item.time), element('span', item.warnings.join(' · ') || title,
      item.warnings.length ? 'deduction' : ''));
    details.append(summary);
    if (item.type === 'SAMPLE') {
      const info = [
        'CPU online  ' + value(data.cpu_online) + '    Mức nhiệt  ' + value(data.thermal),
        'Ngủ thành công / thất bại  ' + value(data.suspend_ok_fail),
        'Thời gian ngủ tích lũy  ' + sleepDuration(data),
        'CPU / GPU / SoC  ' + [data.cpu_C, data.gpu_C, data.soc_C].map(v => value(v,' °C')).join(' / '),
        'Lỗi module / GPU / I/O / kernel  ' + value(data.errors_mod_gpu_io_kernel),
        'Lỗi USB / Wi-Fi / nhiệt  ' + value(data.errors_usb_wifi_thermal),
        'PSI CPU / RAM / I/O  ' + [data.psi_cpu, data.psi_memory, data.psi_io].map(v => value(v, '%')).join(' / '),
        'Trống trên /data  ' + value(data.data_free_pct, '%') + '    Pin  ' + value(data.battery_health),
        ...item.events.map(s => s.name + ' · ' + s.events.map(e => e.label + ' ×' + e.count + ' (' + e.time + ')').join(', ')),
        'Số dòng trong bộ đệm có thể lặp lại ở mẫu tiếp theo.'
      ];
      details.append(element('p', info.join('\n'), 'detail'));
    }
    details.append(element('pre', item.line));
    entries.append(details);
  }
  byId('more').hidden = filtered.length <= limit;
}

let featureData = {};
const sections = {
  core: 'Tùy chọn chính · BBG, root, NTSync',
  pstore: 'Pstore · Lưu log sau khởi động lại',
  extensions: 'SukiSU-Nova · Cấu hình mở rộng',
  bbr: 'TCP BBR và hàng đợi',
  net: 'Net · WireGuard, TPROXY, IPSet, CIFS',
  zram: 'ZRAM và LZ4KD',
  containers: 'DroidSpaces · Docker / LXC',
  build: 'Biên dịch · LTO, KMI, kích thước trang',
  base: 'Hệ tệp và cấu hình nền'
};

function featureRow(name, note, label, tone = '') {
  const row = element('div', '', 'feature');
  const description = element('div', '');
  const heading = element('strong', '');
  name.split('_').forEach((part, index) => {
    if (index) heading.append('_', document.createElement('wbr'));
    heading.append(part);
  });
  description.append(heading);
  if (note) description.append(element('p', note));
  const badge = element('span', label, 'badge ' + tone);
  if (label.length > 20) {
    row.classList.add('long-value');
    badge.replaceChildren();
    label.split(',').forEach((part, index) => {
      if (index) badge.append(',', document.createElement('wbr'));
      badge.append(part);
    });
  }
  row.append(description, badge);
  return row;
}

function featureSection(name, detail, rows, open) {
  const section = document.createElement('details');
  const title = element('summary', '');
  title.append(element('span', name), element('b', detail));
  const grid = element('div', '', 'feature-grid');
  grid.append(...rows);
  section.append(title, grid);
  section.open = open;
  return section;
}

function runtimeNotes(data) {
  function state(key, yes, no) {
    return { yes, no }[data[key]] || 'Chưa đọc được trạng thái';
  }
  const notes = {
    PSTORE: state('pstore_mounted','Đã gắn /sys/fs/pstore','Chưa thấy điểm gắn pstore') + ' · Backend ' + value(data.pstore_backend),
    PSTORE_RAM: 'Ramoops · lưu log trong vùng RAM dành riêng',
    PSTORE_CONSOLE: 'Nhật ký console',
    PSTORE_PMSG: 'Bộ nhớ tin nhắn hệ thống · không thu nội dung',
    PSTORE_FTRACE: 'Dấu vết thực thi',
    KSU_LSM_SECURITY_HOOKS: 'Tích hợp LSM',
    KSU_FEATURE_ADBROOT: 'ADB root',
    KSU_HOSTSREDIRECT: 'Chuyển hướng tệp hosts',
    KSU_HACK_ARM64_BRANCH_LINK: 'ARM64 branch link',
    KSU_SUSFS_INLINE_HOOK: 'SUSFS inline hook',
    BBG: state('bbg_lsm', 'Baseband Guard có trong LSM', 'Không thấy Baseband Guard trong LSM'),
    TCP_CONG_BBR: state('bbr_available', 'BBR có sẵn', 'BBR chưa có sẵn') + ' · TCP mặc định ' + value(data.tcp_default),
    NET_SCH_FQ: 'Qdisc mặc định · ' + value(data.qdisc),
    ZRAM: state('zram_swap', 'Đang dùng làm swap', 'Chưa dùng làm swap') + ' · ' + value(data.zram_algo),
    NTSYNC: state('ntsync_dev', 'Có thiết bị /dev/ntsync', 'Chưa thấy /dev/ntsync'),
    WIREGUARD: state('wg_module', 'Có trong /sys/module', 'Chưa thấy trong /sys/module'),
    MODVERSIONS: 'Kiểm tra CRC khi nạp module',
    LOCALVERSION: 'Clang · ' + value(data.clang),
    CGROUPS: 'cgroup v1 ' + state('fs_cgroup', 'có', 'không') + ' · v2 ' + state('fs_cgroup2', 'có', 'không')
  };
  const filesystems = { CIFS:'cifs', F2FS_FS:'f2fs', EROFS_FS:'erofs', EXFAT_FS:'exfat', OVERLAY_FS:'overlay',
    BINFMT_MISC:'binfmt_misc', POSIX_MQUEUE:'mqueue', DEVTMPFS:'devtmpfs' };
  for (const [key, fs] of Object.entries(filesystems)) {
    notes[key] = state('fs_' + fs, 'Đã đăng ký hệ tệp', 'Chưa đăng ký hệ tệp');
  }
  for (const ns of ['pid', 'ipc', 'user', 'net', 'uts']) {
    notes[ns.toUpperCase() + '_NS'] = state('ns_' + ns, 'Có namespace', 'Chưa thấy namespace');
  }
  for (const [key, controller] of Object.entries({ MEMCG:'memory', CGROUP_PIDS:'pids', CGROUP_DEVICE:'devices' })) {
    notes[key] = state('cg_' + controller, 'Controller đang bật', 'Controller đang tắt');
  }
  return notes;
}

function renderFeatures(data) {
  const query = byId('search').value.trim().toLowerCase();
  const notes = runtimeNotes(data);
  const groups = new Map();
  let group = 'core';
  let total = 0, known = 0, shown = 0;
  const packs = (data.build_extra_packs || '').split('+');
  const expected = { BBG:data.build_enable_bbg, DEFAULT_BBR:data.build_enable_bbr, CRYPTO_LZ4KD:data.build_enable_lz4kd };
  if (packs.includes('ntsync')) expected.NTSYNC = 'true';
  const lto = {thin:'LTO_CLANG_THIN', full:'LTO_CLANG_FULL', none:'LTO_NONE'}[data.build_lto_mode];
  if (lto) expected[lto] = 'true';
  const container = byId('features');
  const opened = new Set([...container.querySelectorAll('details[open]')].map(node => node.dataset.group));
  for (const [key, flag] of Object.entries(data)) {
    if (key.startsWith('group_')) group = key.slice(6);
    if (!key.startsWith('CONFIG_')) continue;
    const name = key.slice(7);
    total++;
    if (flag !== 'NA') known++;
    let note = notes[name] || '';
    const pack = group === 'net' ? 'net' : group === 'containers' ? 'droidspaces' : '';
    const target = pack && packs.includes(pack) ? 'true' : expected[name];
    let mismatch = false;
    if (target === 'true' || target === 'false') {
      const wanted = target === 'true' ? 'y' : 'n';
      mismatch = flag !== 'NA' && wanted !== flag;
      note = [note, 'Bản build yêu cầu ' + wanted + (mismatch ? ' · khác cấu hình' : '')].filter(Boolean).join(' · ');
    }
    const label = {y:'Tích hợp', m:'Dạng module', n:'Tắt', NA:'Chưa rõ', EMPTY:'Trống'}[flag] || flag;
    const title = sections[group].split(' · ')[0];
    if (![title, key, note, label].join(' ').toLowerCase().includes(query)) continue;
    if (!groups.has(group)) groups.set(group, {rows:[], mismatches:0});
    const entry = groups.get(group);
    if (mismatch) entry.mismatches++;
    entry.rows.push(featureRow(key, note, label, mismatch ? 'warning' : flag === 'y' ? 'positive' : ''));
    shown++;
  }
  const first = !container.childElementCount;
  container.replaceChildren();
  for (const [id, {rows, mismatches}] of groups) {
    const count = mismatches ? mismatches + ' khác' : String(rows.length);
    const section = featureSection(sections[id], count, rows, !!query || opened.has(id) || (first && id === 'core'));
    if (id === 'extensions') {
      section.querySelector('summary').after(element('p',
        'Chỉ đọc cấu hình biên dịch. Các cờ này có thể xuất hiện ở nhiều nhánh. “Chưa rõ” nghĩa là không có dữ liệu cho cờ đó.', 'detail'));
    }
    section.dataset.group = id;
    if (mismatches) section.querySelector('b').className = 'deduction';
    container.append(section);
  }
  byId('featureSummary').textContent = 'Đọc được ' + known + '/' + total + ' cấu hình' +
    (query ? ' · ' + shown + ' kết quả' : '') + (!known ? ' · Không đọc được /proc/config.gz' : '');
}

function renderBuild(data) {
  const status = byId('buildStatus');
  const panel = byId('buildOptions');
  panel.replaceChildren();
  const messages = {
    matched: 'Tên phiên bản khớp. Hai bản build có thể trùng tên. Dữ liệu trong tệp chỉ dùng để tham khảo.',
    invalid: 'Tệp không có thông tin phiên bản hợp lệ.',
    mismatch: 'Phiên bản kernel khác tệp. Đã bỏ qua các tùy chọn trong tệp.',
    missing: 'Không tìm thấy hoặc không đọc được Download/BUILD_INFO.md.'
  };
  status.textContent = messages[data.builder_status] || 'Để xem tùy chọn lúc build, chép BUILD_INFO.md của bản đã cài vào Download rồi chọn ô trên.';
  if (data.builder_status !== 'matched') return;
  const provenance = element('article', '', 'provenance');
  provenance.append(element('h3', 'Nguồn ghi trong báo cáo'));
  const info = [['Dự án root', value(data.build_root_impl)]];
  if (data.build_root_impl === 'sukisu-nova') {
    const ref = data.build_root_ref;
    info.push(['Nhánh SukiSU-Nova', ref === 'custom' ? 'Tùy chỉnh' : value(ref)]);
  }
  info.push(['Commit root', value(data.build_root_commit)], ['Commit kernel', value(data.build_kernel_commit)]);
  for (const [label, reading] of info) {
    const row = element('div', '', 'row');
    row.append(element('span', label), element('strong', reading));
    provenance.append(row);
  }
  panel.append(provenance);
  const common = ['feature_preset','root_impl','native_susfs','enable_susfs','enable_kpm','enable_bbg','enable_nomount',
    'enable_stealth_patches','enable_lz4kd','enable_bbr','extra_packs','lto_mode','clang_override','root_branch_override',
    'kernel_suffix','create_release'];
  const custom = data.build_kind === 'custom';
  const specific = custom
    ? ['gki_series','defconfig','kernel_source_url','kernel_branch','kernel_subdir','clone_submodules','extra_clone_specs','anykernel_url']
    : ['gki_version','auto_match_kmi_branch','kernel_branch_override','susfs_commit_override','stock_boot_url','custom_kpm_urls'];
  const rows = [...specific, ...common].map(key => {
    const raw = data['build_' + key];
    const label = {true:'Bật', false:'Tắt', provided:'Đã nhập', unset:'Để trống'}[raw] || raw || 'Chưa rõ';
    return featureRow(key, key === 'gki_version' && raw === 'auto' ? 'Đích · ' + value(data.build_target) : '', label);
  });
  panel.append(featureSection(custom ? 'Custom Source' : 'GKI', 'Báo cáo build', rows, false),
    element('p', 'Chỉ hiển thị khai báo trong báo cáo. Tệp cũ có thể thiếu mục. Không nhập khóa hay nội dung URL.'));
}

const sourceNames = {
  dmesg:'Kernel · dmesg', kernel:'Logcat · kernel', system:'Android · system', events:'Android · events',
  crash:'Android · crash', main:'Android · main', pstore:'Lưu lại · pstore', last_kmsg:'Lưu lại · last_kmsg'
};
const eventNames = {
  panic:'Kernel panic', oops:'Kernel Oops', kernel_watchdog:'Watchdog kernel',
  soft_lockup:'CPU bị kẹt mềm', hard_lockup:'CPU bị kẹt cứng',
  freeze:'Không đóng băng được tác vụ', suspend_device:'Thiết bị không vào ngủ',
  suspend_busy:'Thiết bị bận hoặc chờ đánh thức', suspend_resume:'Lỗi khi đánh thức',
  binder_alloc:'Binder · cấp bộ đệm', binder_delivery:'Binder · không chuyển được giao dịch',
  binder_dead:'Binder · đầu nhận đã dừng', selinux_binder:'SELinux · Binder',
  selinux_service:'SELinux · dịch vụ', selinux_file:'SELinux · tệp hoặc thư mục',
  selinux_socket:'SELinux · socket', selinux_process:'SELinux · tiến trình',
  kernel:'Panic, Oops hoặc CPU bị kẹt', modules:'Nạp module', storage:'Lỗi I/O hoặc UFS',
  gpu:'GPU treo hoặc lỗi', usb:'USB không nhận thiết bị', wifi:'Firmware Wi-Fi', thermal:'Nhiệt tới hạn',
  suspend:'Ngủ hoặc đánh thức thất bại', oom:'Thiếu bộ nhớ', hung:'Tác vụ bị kẹt', rcu:'RCU bị kẹt',
  fs:'Lỗi hệ tệp', binder:'Lỗi giao dịch Binder', selinux:'SELinux từ chối truy cập', anr:'Ứng dụng không phản hồi',
  java:'Ứng dụng gặp lỗi', native:'Tiến trình nhận tín hiệu lỗi', watchdog:'Watchdog hệ thống',
  camera:'Camera', audio:'Âm thanh', display:'Hiển thị', bluetooth:'Bluetooth', modem:'Modem'
};
const sourceStates = {
  empty:'Trống', missing:'Không thấy', denied:'Bị từ chối', unsupported:'Không hỗ trợ',
  timeout:'Quá thời gian', error:'Lỗi đọc', unknown:'Chưa đo'
};

function parseSources(data) {
  return Object.entries(sourceNames).map(([key, name]) => {
    const [state, lines, ...hits] = (data['src_' + key] || 'unknown').split('/');
    const events = hits.map(hit => {
      const [type, count, last] = hit.split('~');
      const time = !last || last === '-' ? 'Không có mốc thời gian' :
        last.startsWith('+') ? last.slice(1) + ' giây sau boot' : last.replace('@', ' ');
      return { type, label:eventNames[type] || type, count:Number(count), time };
    });
    return {key, name, state, lines, events, limited:state !== 'ok' && state !== 'empty'};
  });
}

function renderHistory() {
  const recent = samples.slice(-72).filter(item => Object.entries(item.data).some(([key, reading]) =>
    key.startsWith('src_') && /^(ok\/|empty$)/.test(reading)));
  const history = new Map();
  for (const sample of recent) {
    const labels = new Set(sample.events.flatMap(source => source.events.map(event => event.label)));
    for (const label of labels) {
      const entry = history.get(label) || { count:0, first:sample.time };
      entry.count++;
      entry.last = sample.time;
      history.set(label, entry);
    }
  }
  byId('historyTitle').textContent = 'Lịch sử sự kiện · ' + recent.length + ' mẫu có dữ liệu';
  const rows = [...history].sort((a,b) => b[1].count - a[1].count).map(([label, item]) =>
    featureRow(label, item.first === item.last ? item.last : item.first + ' – ' + item.last, item.count + ' mẫu'));
  const grid = element('div', '', 'feature-grid');
  grid.append(...(rows.length ? rows : [element('p', recent.length ? 'Chưa ghi nhận sự kiện.' : 'Đang chờ mẫu có dữ liệu nguồn log.')]));
  byId('eventHistory').replaceChildren(grid);
}

function renderEnvironment(data) {
  const sources = parseSources(data);
  const readable = sources.filter(item => !item.limited);
  const active = sources.filter(item => item.state === 'ok');
  const current = active.filter(item => !['pstore','last_kmsg'].includes(item.key));
  const groups = new Set(current.flatMap(item => item.events.map(event => event.label)));
  byId('overview').hidden = false;
  byId('coverageTitle').textContent = readable.length + '/' + sources.length + ' nguồn đọc được · ' + active.length + ' có dữ liệu';
  byId('eventSummary').textContent = groups.size ? 'Phiên hiện tại · ' + [...groups].join(' · ') :
    current.length ? 'Chưa thấy dấu hiệu khớp trong các nguồn của phiên này.' : 'Chưa có dữ liệu của phiên hiện tại.';
  const hints = [];
  if (data.env_uid && data.env_uid !== '0' && data.env_uid !== 'NA') hints.push('Tiến trình đọc log không chạy với UID 0.');
  if (sources[0].state !== 'ok') hints.push(sources[1].state === 'ok' ?
    'Có logcat kernel để tham khảo khi thiếu dmesg.' : 'Cả dmesg và logcat kernel đều thiếu dữ liệu.');
  if (data.tool_logcat === 'no') hints.push('Không tìm thấy lệnh logcat.');
  if (['Permissive','Disabled'].includes(data.env_selinux)) hints.push('SELinux đang ở chế độ ' + data.env_selinux + '. Kết quả có thể khác khi dùng Enforcing.');
  const saved = active.filter(item => ['pstore','last_kmsg'].includes(item.key)).flatMap(item => item.events.map(e => e.label));
  if (saved.length) hints.push('Log lưu lại, không tính điểm · ' + [...new Set(saved)].join(' · '));
  byId('envHint').textContent = hints.join(' ');
  const filter = byId('sourceFilter').value;
  const visible = sources.filter(item => filter === 'all' || (filter === 'limited' ? item.limited : item.events.length));
  const cards = visible.map(item => {
    const details = document.createElement('details');
    const summary = element('summary', '');
    const badge = item.state === 'ok' ? item.lines + ' dòng' : sourceStates[item.state] || sourceStates.unknown;
    summary.append(element('span', item.name), element('b', badge, item.limited ? 'deduction' : ''));
    details.append(summary);
    if (item.events.length) {
      const note = element('p', item.events.map(e => e.label + ' ×' + e.count).join(' · '), 'detail');
      note.classList.add('deduction');
      summary.firstChild.append(note);
      for (const event of item.events) {
        const row = element('div', '', 'row');
        const description = element('div', event.label);
        description.append(element('p', 'Gần nhất · ' + event.time));
        row.append(description, element('strong', '×' + event.count));
        details.append(row);
      }
    } else {
      const reason = {
        ok:'Không có dòng khớp các nhóm đang kiểm tra.',
        empty:'Nguồn đọc được nhưng chưa có bản ghi.',
        missing:'Không thấy tệp, thư mục hoặc lệnh cần thiết trong môi trường hiện tại.',
        denied:'Hệ thống từ chối yêu cầu đọc.',
        unsupported:'Thiết bị không hỗ trợ bộ đệm hoặc tham số này.',
        timeout:'Không nhận được dữ liệu trong giới hạn thời gian.',
        error:'Lệnh đọc thất bại. Dữ liệu không được dùng để kết luận.'
      };
      details.append(element('p', reason[item.state] || 'Chưa có dữ liệu.', 'detail'));
    }
    if (['pstore','last_kmsg'].includes(item.key)) details.append(element('p', 'Có thể thuộc phiên trước. Không tính điểm.', 'detail'));
    return details;
  });
  byId('sources').replaceChildren(...(cards.length ? cards : [element('p','Không có nguồn phù hợp.')]));

  const toolNames = ['dmesg','logcat','dumpsys','timeout','gzip'];
  const tools = toolNames.filter(name => data['tool_' + name] === 'yes');
  const measured = key => data[key] && data[key] !== 'NA';
  const count = key => sourceStates[data[key]] || value(data[key]);
  const rows = [
    ['Android API / CPU', '', value(data.env_sdk) + ' / ' + value(data.env_arch)],
    ['UID đọc log / SELinux', '', value(data.env_uid) + ' / ' + value(data.env_selinux)],
    ['Lệnh có sẵn', tools.join(' · '), tools.length + '/' + toolNames.length],
    ['Cấu hình kernel', '/proc/config.gz', Object.keys(data).some(k => k.startsWith('CONFIG_') && measured(k)) ? 'Đọc được' : 'Chưa rõ'],
    ['Nguồn đo giấc ngủ', 'Thành công / thất bại', value(data.suspend_source) + ' · ' + value(data.suspend_ok_fail)],
    ['Pstore', 'Điểm gắn / backend', ({yes:'Đã gắn', no:'Chưa thấy'}[data.pstore_mounted] || '—') + ' / ' + value(data.pstore_backend)],
    ['Mức nhiệt Android', 'thermalservice', value(data.env_thermal)],
    ['Áp lực CPU / RAM / I/O', 'PSI trong 10 giây', ['cpu','memory','io'].map(k => value(data['psi_' + k], '%')).join(' / ')],
    ['Tệp ANR / tombstone', 'Có thể còn từ phiên trước', count('env_anr') + ' / ' + count('env_tombstones')]
  ];
  const grid = element('div', '', 'feature-grid');
  grid.append(...rows.map(row => featureRow(...row)));
  byId('environmentData').replaceChildren(grid);
}

function renderDiagnostics(data) {
  const recent = samples.slice(-72);
  const last = recent.at(-1);
  const missing = '—';
  const errors = last?.data.errors_usb_wifi_thermal?.split('/') || [];
  const thermalLevels = recent.map(item => item.data.thermal).filter(n => /^[0-6]$/.test(n));
  const severe = thermalLevels.filter(n => Number(n) >= 3).length;
  function heatContext(label, status) {
    const group = recent.filter(item => item.data.status === status).map(item => item.data);
    const degrees = group.map(item => Number(item.battery_C)).filter(Number.isFinite);
    const levels = group.filter(item => /^[0-6]$/.test(item.thermal));
    const high = levels.filter(item => Number(item.thermal) >= 3).length;
    const peak = degrees.length ? Math.max(...degrees).toFixed(1) + ' °C' : '—';
    const warnings = levels.length ? high + '/' + levels.length : '—';
    return [label, peak + ' · ' + warnings, high > 0, 'Giới hạn nhiệt · ' + label.toLowerCase()];
  }
  const counts = /^\d+\/\d+$/.test(data.suspend_ok_fail) ? data.suspend_ok_fail.split('/').map(Number) : [];
  const tries = counts[0] + counts[1];
  const failed = Object.entries(sleepPhases).filter(([key]) => Number(data['failed_' + key]) > 0)
    .map(([key, name]) => [name, data['failed_' + key]]);
  const signals = new Set();
  function collectSignals(sources) {
    for (const item of sources) {
      if (item.key === 'pstore' || item.key === 'last_kmsg') continue;
      for (const event of item.events) if (/^(freeze|suspend)/.test(event.type)) signals.add(event.label);
    }
  }
  collectSignals(parseSources(data));
  for (const sample of recent) collectSignals(sample.events);
  const dropped = recent.filter(item => item.data.suspend_ms_state === 'invalid').length;
  byId('sleepAlert').hidden = !dropped && data.suspend_ms_state !== 'invalid';
  byId('sleepAlert').textContent = 'Đã loại thời lượng ngủ bất hợp lý' +
    (dropped ? ' trong ' + dropped + ' mẫu' : '') + '. Điểm ngủ chỉ dùng số lần thành công và thất bại.';
  const groups = [
    ['Nhiệt độ · vùng nóng nhất', [
      ['CPU', value(data.cpu_C, ' °C')], ['GPU', value(data.gpu_C, ' °C')], ['SoC', value(data.soc_C, ' °C')],
      ['Mức giới hạn hiện tại', value(data.env_thermal), Number(data.env_thermal) >= 3]
    ]],
    ['Nhiệt pin cao nhất · mẫu mức 3 trở lên', [
      heatContext('Đang sạc','Charging'), heatContext('Dùng pin','Discharging'),
      heatContext('Đầy pin','Full'), heatContext('Không sạc','Not charging')
    ]],
    ['Chế độ ngủ · tích lũy', [
      ['Nguồn bộ đếm', value(data.suspend_source)],
      ['Thành công / thất bại', value(data.suspend_ok_fail)],
      ['Tỷ lệ thất bại', tries ? (counts[1] * 100 / tries).toFixed(1) + '%' : missing],
      ['Thời lượng Android', sleepDuration(data)],
      ...failed,
      ['Dấu hiệu trong log', [...signals].join(' · ') || 'Chưa thấy']
    ]],
    ['Pin và nguồn', [
      ['Mức pin hiện tại', value(data.battery, '%')],
      ['Nhiệt độ pin', value(data.battery_C, ' °C')],
      ['Tình trạng pin', value(data.battery_health), /^(Overheat|Cold|Dead|Over voltage)/i.test(data.battery_health)],
      ['Điện áp', value(data.volts, ' V')],
      ['Số chu kỳ sạc', value(data.cycles)]
    ]],
    ['Lưu trữ', [
      ['Dung lượng trống', value(data.data_free_MiB, ' MiB')],
      ['Tỷ lệ trống', value(data.data_free_pct, '%'), Number(data.data_free_pct) < 5],
      ['Hệ tệp /data', value(data.data_fs)],
      ['Chế độ /data', { ro: 'Chỉ đọc', rw: 'Đọc và ghi' }[data.data_mode] || missing, data.data_mode === 'ro']
    ]],
    ['RAM và ZRAM', [
      ['Tổng RAM', value(data.mem_total_MiB, ' MiB')],
      ['Swap đã dùng / tổng', value(data.swap_used_MiB) + ' / ' + value(data.swap_total_MiB, ' MiB')],
      ['Thiết bị ZRAM đọc được', value(data.zram_nodes)],
      ['Dữ liệu gốc trên ZRAM', value(data.zram_data_MiB, ' MiB')],
      ['RAM ZRAM sử dụng', value(data.zram_ram_MiB, ' MiB')],
      ['Tiến trình bị OOM kết thúc từ khi boot', value(data.oom), Number(data.oom) > 0]
    ]],
    ['Tải hệ thống', [
      ['Xung GPU', value(data.gpu_MHz, ' MHz')],
      ['Tải GPU · MediaTek GED', value(data.gpu_load_pct, '%')],
      ['PSI CPU', value(data.psi_cpu, '%')],
      ['PSI RAM', value(data.psi_memory, '%')],
      ['PSI I/O', value(data.psi_io, '%')]
    ]],
    ['Wi-Fi · ' + value(data.wifi_iface), [
      ['Trạng thái giao diện', value(data.wifi_state)],
      ['Lỗi nhận gói', value(data.rx_err), Number(data.rx_err) > 0],
      ['Lỗi gửi gói', value(data.tx_err), Number(data.tx_err) > 0]
    ]],
    ['Nhật ký phần cứng', [
      ['Mẫu gần nhất', last?.time || missing],
      ['Dòng lỗi USB', value(errors[0]), Number(errors[0]) > 0],
      ['Dòng lỗi firmware Wi-Fi', value(errors[1]), Number(errors[1]) > 0],
      ['Dòng lỗi nhiệt', value(errors[2]), Number(errors[2]) > 0],
      ['Mẫu nhiệt mức 3 trở lên', thermalLevels.length ? severe + '/' + thermalLevels.length : missing]
    ]]
  ];
  const flagged = groups.flatMap(([, rows]) => rows.filter(([, , warn]) => warn).map(([label,,, warning]) => warning || label));
  byId('healthAlert').hidden = !flagged.length;
  byId('healthAlert').textContent = 'Cần kiểm tra · ' + flagged.join(', ');
  byId('diagnostics').replaceChildren(...groups.map(([heading, rows]) => {
    const card = document.createElement('article');
    card.append(element('h3', heading));
    for (const [label, reading, warn] of rows) {
      const row = element('div', '', warn ? 'row warning' : 'row');
      row.append(element('span', label), element('strong', reading));
      card.append(row);
    }
    return card;
  }));
}

async function refresh(exportFile = false) {
  const button = byId('refresh');
  const save = byId('export');
  const status = byId('exportStatus');
  if (button.disabled) return;
  button.disabled = save.disabled = byId('useBuild').disabled = byId('deepScan').disabled = true;
  byId('envTime').textContent = 'Đang đọc các nguồn…';
  status.hidden = true;
  const active = exportFile ? save : button;
  active.setAttribute('aria-busy', 'true');
  const message = byId('message');
  byId('guide').hidden = byId('failure').hidden = byId('retry').hidden = true;
  message.className = '';
  message.textContent = exportFile ? 'Đang xuất log…' : 'Đang đọc dữ liệu…';
  try {
    const [kernel, features, ...logs] = (await readReport()).trim().split(/\r?\n/);
    if (!features || !features.includes('bbg_lsm=')) throw new Error('Thiếu kết quả kiểm tra. Hãy kiểm tra phiên bản module.');
    byId('kernel').textContent = kernel;
    records = logs.map(parseLog).filter(Boolean);
    const latestBoot = records.map(item => item.type).lastIndexOf('BOOT');
    samples = records.slice(latestBoot + 1).filter(item => item.type === 'SAMPLE');
    const latest = samples.at(-1);
    message.textContent = latest ? 'Mẫu gần nhất · ' + latest.time : 'Đang chờ mẫu đầu tiên sau khi khởi động.';
    message.className = '';
    if (latest?.warnings.length) {
      message.textContent += ' · ' + latest.warnings.join(' · ');
      message.className = 'warning';
    }
    const data = fields(features);
    byId('dashboard').hidden = byId('panels').hidden = false;
    renderDevice(data);
    const rating = renderRating(records[latestBoot], data);
    renderSummary();
    renderLogs();
    featureData = data;
    renderFeatures(data);
    renderBuild(data);
    renderDiagnostics(data);
    renderEnvironment(data);
    renderHistory();
    byId('checkedAt').textContent = 'Đã kiểm tra lúc ' + new Date().toLocaleTimeString('vi-VN');
    byId('healthTime').textContent = byId('checkedAt').textContent;
    byId('envTime').textContent = byId('checkedAt').textContent + (data.env_depth === '3000' ? ' · Quét sâu' : '');
    if (exportFile) {
      status.hidden = false;
      try {
        const filename = (await readReport(true, rating)).trim();
        if (!/^(?:KernelHealth|TB322FC)-\d{8}-\d{6}-[a-zA-Z0-9]+\.txt$/.test(filename)) {
          throw new Error('Không xác nhận được tên báo cáo. Hãy kiểm tra Download.');
        }
        status.className = 'positive';
        status.textContent = 'Đã lưu toàn bộ log tại Download/' + filename;
      } catch (error) {
        status.className = 'warning';
        status.textContent = error.message;
      }
    }
  } catch (error) {
    records = [];
    samples = [];
    featureData = {};
    byId('device').hidden = byId('dashboard').hidden = byId('panels').hidden = true;
    byId('failure').hidden = byId('retry').hidden = false;
    byId('guide').hidden = typeof window.ksu?.exec === 'function';
    byId('retry').textContent = byId('deepScan').checked || byId('useBuild').checked ?
      'Thử lại với kiểm tra cơ bản' : 'Thử lại';
    message.textContent = error.message;
  } finally {
    active.removeAttribute('aria-busy');
    save.disabled = byId('dashboard').hidden;
    button.disabled = byId('useBuild').disabled = byId('deepScan').disabled = false;
  }
}

const tabs = { showLog: 'logs', showHealth: 'health', showChecks: 'checks', showEnv:'environment' };
for (const button of Object.keys(tabs)) {
  byId(button).setAttribute('aria-controls', tabs[button]);
  byId(button).onclick = () => {
    const panels = byId('panels');
    if (panels.getBoundingClientRect().top < 0) panels.scrollIntoView();
    for (const [id, section] of Object.entries(tabs)) {
      byId(id).setAttribute('aria-pressed', String(id === button));
      byId(section).hidden = id !== button;
    }
  };
}

byId('metric').onchange = drawChart;
byId('useBuild').onchange = () => refresh();
byId('deepScan').onchange = () => refresh();
byId('search').oninput = () => renderFeatures(featureData);
byId('filter').onchange = () => { limit = 20; renderLogs(); };
byId('sourceFilter').onchange = () => { if (featureData.bbg_lsm) renderEnvironment(featureData); };
byId('more').onclick = () => { limit += 20; renderLogs(); };
byId('refresh').onclick = () => refresh();
byId('retry').onclick = () => {
  byId('deepScan').checked = byId('useBuild').checked = false;
  refresh();
};
byId('export').onclick = () => refresh(true);
if (window.ResizeObserver) new ResizeObserver(drawChart).observe(byId('chart'));
else window.addEventListener('resize', drawChart);
refresh();
