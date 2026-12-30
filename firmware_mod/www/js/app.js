/* Fixed by AI (Claude): web interface of the camera.
 * Data from the camera is only ever written with textContent / properties,
 * never as HTML. */
'use strict';

const page = document.getElementById('page');

function el(tag, props, ...children) {
	const node = Object.assign(document.createElement(tag), props || {});
	node.append(...children.filter(c => c !== null && c !== undefined));
	return node;
}

function toast(text) {
	const t = document.getElementById('toast');
	t.textContent = text;
	t.hidden = false;
	clearTimeout(toast.timer);
	toast.timer = setTimeout(() => { t.hidden = true; }, 3500);
}

async function api(path, data) {
	const options = { headers: { 'X-Requested-With': 'XMLHttpRequest' }, cache: 'no-store' };
	if (data) {
		options.method = 'POST';
		options.body = new URLSearchParams(data);
	}
	const response = await fetch('cgi-bin/' + path, options);
	const json = await response.json().catch(() => ({}));
	if (!response.ok || json.error === 'true') {
		throw new Error(json.description || 'Request failed (' + response.status + ')');
	}
	return json;
}

async function run(promise, done) {
	try {
		const result = await promise;
		if (done) toast(done);
		return result;
	} catch (error) {
		toast(error.message);
		return null;
	}
}

/* each visit of a page draws into its own "view", so a slow answer for a page
 * that was left does not show up on the next one */
function card(view, title, ...children) {
	const section = el('section', { className: 'card' }, title ? el('h2', { textContent: title }) : null, ...children);
	view.append(section);
	return section;
}

function actionButton(text, cmd, options = {}) {
	return el('button', {
		type: 'button', textContent: text, className: options.className || '',
		onclick: () => {
			if (options.confirm && !window.confirm(options.confirm)) return;
			run(api('action.sh', { cmd }), 'Done');
		}
	});
}

/* a switch that shows whether something is on; change(on) is called when it is
 * used and says, as a promise, whether it worked: if not, it goes back */
function toggle(on, change) {
	const box = el('input', { type: 'checkbox' });
	const word = el('span', { className: 'word' });
	const set = value => {
		box.checked = value === true;
		word.textContent = value === true ? 'On' : value === false ? 'Off' : '?';
	};
	box.setAttribute('role', 'switch');
	box.onchange = async () => {
		const wanted = box.checked;
		set(wanted);
		if (!change) return;
		box.disabled = true;
		if (!await change(wanted)) set(!wanted);
		box.disabled = false;
	};
	set(on);
	const node = el('label', { className: 'switch' }, box, el('span', { className: 'slider' }), word);
	return Object.assign(node, { box, set });
}

/* one line of a table: name, control and explanation */
function line(label, control, text) {
	if (control.box) control.box.setAttribute('aria-label', label);
	return el('div', { className: 'row' }, el('span', { textContent: label }),
		el('div', { className: 'value' }, control, text ? el('small', { textContent: text }) : null));
}

/* services, with the names of yi-hack v4 */
const service = (system, key, label, text) => line(label, toggle(system[key] === 'yes', async on =>
	await run(api('set_configs.sh?conf=system', { [key]: on ? 'yes' : 'no' }), label + (on ? ' is on' : ' is off')) !== null), text);

/* ---------------- settings forms ---------------- */

const onOff = [['on', 'On'], ['off', 'Off']];
const yesNo = [['true', 'Yes'], ['false', 'No']];
const rates = ['8000', '16000', '24000', '44100', '48000'].map(v => [v, v]);

/* [key, label, type or list of options]; 'secret' is never read back */
const FORMS = {
	video: [
		['CODEC', 'Codec', [['H264', 'H264'], ['MJPG', 'MJPEG']]],
		['RTSPOPTS', 'Video size', [['', 'Default'], ...['640x360', '768x432', '960x540', '1280x720', '1600x900', '1920x1080']
			.map(s => ['-W' + s.replace('x', ' -H'), s])]],
		['BITRATE', 'Bitrate (kbps)', 'number'],
		['VIDEOFORMAT', 'Format', [['0', 'Fixed QP'], ['1', 'CBR'], ['2', 'VBR'], ['3', 'SMART']]],
		['FRAMERATE_NUM', 'Frames per second', 'number'],
		['FLIP', 'Flip image', [['OFF', 'Off'], ['ON', 'On']]],
		['PORT', 'RTSP port', 'number'],
		['USERNAME', 'RTSP user', 'text'],
		['USERPASSWORD', 'RTSP password', 'secret'],
		['AUDIOFORMAT', 'Audio format', [['OFF', 'Off'], ['PCM', 'PCM (Home Assistant)'], ['PCMU', 'PCMU (Home Assistant)'],
			['OPUS', 'OPUS'], ['MP3', 'MP3 (no sound in Home Assistant live)']]],
		['AUDIOINBR', 'Sample rate in', rates],
		['AUDIOOUTBR', 'Sample rate out', rates],
		['HWVOLUME', 'Microphone volume (0 to 120, 60 = as it is, 20 more = twice as loud)', 'number'],
		['SWVOLUME', 'Extra software volume (%, -1 = off)', 'number'],
		['FILTER', 'Noise filter (0 to 6)', 'number'],
		['HIGHPASSFILTER', 'High pass filter', [['ON', 'On'], ['OFF', 'Off']]],
		['AECFILTER', 'Echo cancellation (PCM or PCMU, microphone at 8000 Hz)', [['ON', 'On'], ['OFF', 'Off']]],
		['TALK', 'Talk from Home Assistant (port 8555)', [['ON', 'On'], ['OFF', 'Off']]],
		['TALKVOLUME', 'Talk volume (0 to 100)', 'number']
	],
	motion: [
		['motion_detection', 'Motion detection', onOff],
		['motion_sensitivity', 'Sensitivity', [['0', 'Very low'], ['1', 'Low'], ['2', 'Moderate'], ['3', 'High'], ['4', 'Very high']]],
		['motion_tracking', 'Follow the movement', onOff],
		['tracking_step', 'How far it turns each time', [['100', 'Short'], ['200', 'Normal'], ['300', 'Far'], ['400', 'Very far']]],
		['region_of_interest', 'Region (x0,y0,x1,y1)', 'text'],
		['motion_indicator_color', 'Indicator colour (-1 = none, 0 to 7)', 'number'],
		['motion_timeout', 'Go back to the home position after (s, -1 = never)', 'number'],
		['motion_trigger_led', 'Light the yellow LED', yesNo],
		['night_mode_event_delay', 'Ignore after night mode change (s)', 'number'],
		['publish_mqtt_message', 'MQTT: publish motion', yesNo],
		['publish_mqtt_snapshot', 'MQTT: publish picture', yesNo],
		['publish_mqtt_video', 'MQTT: publish video', yesNo],
		['save_snapshot', 'Save pictures on the card', yesNo],
		['max_snapshot_days', 'Days of pictures to keep', 'number'],
		['save_video', 'Save videos on the card', yesNo],
		['max_video_days', 'Days of videos to keep', 'number'],
		['video_duration', 'Video length (s)', 'number'],
		['video_use_rtsp', 'Record from the video stream', yesNo],
		['ftp_snapshot', 'FTP: send pictures', yesNo],
		['ftp_video', 'FTP: send videos', yesNo],
		['ftp_host', 'FTP server', 'text'],
		['ftp_port', 'FTP port', 'number'],
		['ftp_username', 'FTP user', 'text'],
		['ftp_password', 'FTP password', 'secret'],
		['ftp_stills_dir', 'FTP picture folder', 'text'],
		['ftp_videos_dir', 'FTP video folder', 'text'],
		['smb_snapshot', 'SMB: send pictures', yesNo],
		['smb_video', 'SMB: send videos', yesNo],
		['smb_share', 'SMB share', 'text'],
		['smb_username', 'SMB user', 'text'],
		['smb_password', 'SMB password', 'secret'],
		['smb_stills_path', 'SMB picture folder', 'text'],
		['smb_videos_path', 'SMB video folder', 'text']
	],
	osd: [
		['ENABLE_OSD', 'Show text on the image', yesNo],
		['OSD', 'Text', 'text'],
		['DISPLAY_AXIS', 'Add the motor position', yesNo],
		['COLOR', 'Colour (0 to 8)', 'number'],
		['SIZE', 'Size (0 to 3)', 'number'],
		['POSY', 'Vertical position', 'number'],
		['FIXEDW', 'Fixed width (0 or 1)', 'number'],
		['SPACE', 'Space between letters', 'number'],
		['FONTNAME', 'Font', 'font']
	],
	night: [
		['autonight_mode', 'Automatic night mode by', [['sw', 'Software'], ['hw', 'Light sensor']]],
		['ir_led_off', 'Keep the IR LEDs off (window)', yesNo],
		['sw_parameters', 'Software parameters', 'text'],
		['hw_parameters', 'Sensor parameters', 'text'],
		['AVG', 'Readings to average', 'number']
	],
	storage: [
		['FREE_SPACE', 'Keep free (%, 1 to 50)', 'number']
	],
	timelapse: [
		['TIMELAPSE_INTERVAL', 'Interval (s)', 'text'],
		['TIMELAPSE_DURATION', 'Duration (min, 0 = no limit)', 'number']
	],
	mqtt: [
		['HOST', 'Broker address', 'text'],
		['PORT', 'Broker port', 'number'],
		['USER', 'User', 'text'],
		['PASS', 'Password', 'secret'],
		['LOCATION', 'Location', 'text'],
		['DEVICE_NAME', 'Device name', 'text'],
		['AUTODISCOVERY_PREFIX', 'Home Assistant discovery prefix', 'text'],
		['STATUSINTERVAL', 'Status interval (s)', 'number'],
		['LIGHT_SENSOR', 'Light level', [['false', 'Do not publish'], ['hw', 'Light sensor'], ['virtual', 'From the image']]]
	],
	network: [
		['HOSTNAME', 'Hostname (name on the network)', 'text'],
		['TIMEZONE', 'Time zone', 'timezone'],
		['NTP_SERVER', 'Time server', 'text'],
		['WIFI_SSID', 'Wi-Fi network', 'text'],
		['WIFI_PASSWORD', 'New Wi-Fi password', 'secret'],
		['SSH_PORT', 'SSH port', 'number'],
		['SSH_PASSWORD', 'SSH login with password', onOff],
		['SSH_KEY', 'SSH public keys', 'area']
	]
};

async function fontOptions(values) {
	const names = (values.FONTS || '').split(';').filter(Boolean);
	return [['', 'Default'], ...names.map(n => [values.FONT_DIR + '/' + n, n])];
}

async function timezoneOptions() {
	const text = await (await fetch('json/timezones.tsv')).text();
	return text.split('\n').filter(Boolean).map(l => l.split('\t')[0]).map(n => [n, n]);
}

async function settingsForm(view, name, title, note) {
	const values = await run(api('get_configs.sh?conf=' + name));
	if (!values) return;
	const inputs = [];
	const form = el('form', {});
	for (const [key, label, type] of FORMS[name]) {
		let input;
		let options = Array.isArray(type) ? type : null;
		if (options && options.length === 2 && /^(On|Yes)$/.test(options[0][1])) {
			const sw = toggle(/^(on|yes|true)$/i.test(values[key] || ''));
			const item = { key, input: { get value() { return sw.box.checked ? options[0][0] : options[1][0]; } } };
			item.initial = item.input.value;
			inputs.push(item);
			sw.box.id = name + '-' + key;
			form.append(line(label, sw));
			continue;
		}
		if (type === 'font') options = await fontOptions(values);
		if (type === 'timezone') options = await timezoneOptions();
		const current = values[key] === undefined ? '' : values[key];
		if (options) {
			input = el('select', {});
			/* keep a value that is not in the list instead of changing it silently */
			if (!options.some(o => o[0] === current)) options = [[current, current || '(not set)'], ...options];
			input.append(...options.map(([value, text]) => el('option', { value, textContent: text })));
			input.value = current;
		} else if (type === 'area') {
			input = el('textarea', { value: current });
		} else if (type === 'secret') {
			input = el('input', { type: 'password', autocomplete: 'new-password',
				placeholder: values[key + '_SET'] === 'yes' ? 'unchanged' : 'not set' });
		} else {
			input = el('input', { type, value: current });
		}
		input.id = name + '-' + key;
		inputs.push({ key, input, initial: input.value });
		let control = input;
		if (type === 'secret') {
			/* Fixed by AI (Claude): shows what is being typed; the saved password is never sent to the page */
			const toggle = el('button', { type: 'button', textContent: 'Show' });
			toggle.onclick = () => {
				const hidden = input.type === 'password';
				input.type = hidden ? 'text' : 'password';
				toggle.textContent = hidden ? 'Hide' : 'Show';
			};
			input.autocapitalize = 'off';
			input.spellcheck = false;
			control = el('span', { className: 'secret' }, input, toggle);
		}
		form.append(el('div', { className: 'row' }, el('label', { htmlFor: input.id, textContent: label }), control));
	}
	form.append(el('div', { className: 'buttons' }, el('button', { className: 'primary', textContent: 'Save' })));
	form.onsubmit = async event => {
		event.preventDefault();
		/* only what was changed is sent */
		const changed = {};
		for (const item of inputs) {
			if (item.input.value !== item.initial) changed[item.key] = item.input.value;
		}
		if (changed.WIFI_PASSWORD) changed.WIFI_SSID = document.getElementById('network-WIFI_SSID').value;
		if (!Object.keys(changed).length) return toast('Nothing to save');
		/* the video takes some seconds to start again */
		const save = form.querySelector('button.primary');
		save.disabled = true;
		save.textContent = 'Saving…';
		if (await run(api('set_configs.sh?conf=' + name, changed), 'Saved')) {
			inputs.forEach(item => { item.initial = item.input.value; });
		}
		save.disabled = false;
		save.textContent = 'Save';
	};
	card(view, title, note ? el('p', { className: 'note', textContent: note }) : null, form);
}

/* ---------------- picture and sound ---------------- */

async function savePicture() {
	const response = await fetch('cgi-bin/snapshot.sh?t=' + Date.now(), { cache: 'no-store' }).catch(() => null);
	const blob = response && response.ok ? await response.blob() : null;
	if (!blob || !blob.size) return toast('No picture from the camera');
	const now = new Date(Date.now() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 19).replace(/[T:]/g, '-');
	const link = el('a', { href: URL.createObjectURL(blob), download: 'dafang-' + now + '.jpg' });
	link.click();
	setTimeout(() => URL.revokeObjectURL(link.href), 10000);
}

/* The speaker program of the camera only plays 16 bit mono sound at 8000 Hz. */
async function toCameraSound(blob) {
	const context = new AudioContext();
	const sound = await context.decodeAudioData(await blob.arrayBuffer());
	context.close();
	const offline = new OfflineAudioContext(1, Math.max(1, Math.ceil(sound.duration * 8000)), 8000);
	const source = offline.createBufferSource();
	source.buffer = sound;
	source.connect(offline.destination);
	source.start();
	const samples = (await offline.startRendering()).getChannelData(0);
	const pcm = new DataView(new ArrayBuffer(samples.length * 2));
	samples.forEach((s, i) => pcm.setInt16(i * 2, Math.max(-1, Math.min(1, s)) * 32767, true));
	return pcm.buffer;
}

/* Fixed by AI (Claude): the sound of the microphone, as it comes from listen.sh */
function listenButton() {
	const button = el('button', { type: 'button', textContent: 'Listen' });
	let stop = null;
	const muLaw = byte => {
		byte = ~byte & 255;
		const value = (((byte & 15) << 3) + 132 << (byte >> 4 & 7)) - 132;
		return (byte & 128 ? -value : value) / 32768;
	};
	const play = async () => {
		/* before anything that takes time: phones only allow it right after the touch */
		const context = new AudioContext();
		const request = new AbortController();
		const mp3 = new Audio();
		let playing = true;
		stop = () => {
			if (!playing) return;
			playing = false;
			stop = null;
			request.abort();
			mp3.pause();
			mp3.removeAttribute('src');
			context.close();
			button.textContent = 'Listen';
		};
		const end = stop;
		button.textContent = 'Stop listening';
		try {
			const info = await api('listen.sh?get=format');
			if (!playing) return;
			if (info.format === 'MP3') {
				mp3.onended = mp3.onerror = end;
				mp3.src = 'cgi-bin/listen.sh?t=' + Date.now();
				await mp3.play();
				return;
			}
			const response = await fetch('cgi-bin/listen.sh', { cache: 'no-store', signal: request.signal });
			if (!response.ok) throw new Error((await response.json().catch(() => ({}))).description || 'No sound from the camera');
			const reader = response.body.getReader();
			const rate = Number(info.rate) || 8000;
			const size = info.format === 'PCM' ? 2 : 1;
			let rest = new Uint8Array(0);
			let at = 0;
			while (playing) {
				const { done, value } = await reader.read();
				if (done) break;
				/* the page was changed */
				if (!button.isConnected) return end();
				const bytes = new Uint8Array(rest.length + value.length);
				bytes.set(rest);
				bytes.set(value, rest.length);
				const count = Math.floor(bytes.length / size);
				/* a tenth of a second at a time */
				if (count < rate / 10) { rest = bytes; continue; }
				rest = bytes.slice(count * size);
				const now = context.currentTime;
				/* too far behind: leave some out instead of staying late */
				if (at > now + 1.5) continue;
				const sound = context.createBuffer(1, count, rate);
				const samples = sound.getChannelData(0);
				const data = new DataView(bytes.buffer);
				for (let i = 0; i < count; i++) samples[i] = size === 2 ? data.getInt16(i * 2) / 32768 : muLaw(bytes[i]);
				const source = context.createBufferSource();
				source.buffer = sound;
				source.connect(context.destination);
				if (at < now + 0.05) at = now + 0.3;
				source.start(at);
				at += sound.duration;
			}
		} catch (error) {
			if (playing) toast(error.message);
		}
		end();
	};
	button.onclick = () => stop ? stop() : play();
	return button;
}

function talkControls() {
	/* browsers only give the microphone to pages opened with https */
	if (!window.isSecureContext || !navigator.mediaDevices) {
		return [el('a', { href: 'https://' + location.hostname + '/#live', textContent: 'Open with https to talk through the camera' })];
	}
	const volume = el('select', { title: 'Speaker volume' }, ...[['40', 'Low'], ['60', 'Normal'], ['80', 'Loud'], ['100', 'Maximum']]
		.map(([value, text]) => el('option', { value, textContent: 'Volume: ' + text })));
	volume.value = '60';
	volume.className = 'short';
	const button = el('button', { type: 'button', textContent: 'Talk' });
	let recorder = null;
	const send = async blob => {
		button.textContent = 'Sending…';
		button.disabled = true;
		const body = await toCameraSound(blob).catch(() => null);
		if (!body) toast('The browser could not convert the sound');
		else {
			await run(fetch('cgi-bin/speaker.sh?vol=' + volume.value, { method: 'POST', body,
				headers: { 'X-Requested-With': 'XMLHttpRequest', 'Content-Type': 'application/octet-stream' } }).then(async r => {
				const json = await r.json().catch(() => ({}));
				if (!r.ok || json.error === 'true') throw new Error(json.description || 'Request failed (' + r.status + ')');
			}), 'Playing on the camera');
		}
		button.textContent = 'Talk';
		button.disabled = false;
	};
	button.onclick = async () => {
		if (recorder) return recorder.stop();
		const stream = await navigator.mediaDevices.getUserMedia({ audio: true }).catch(() => null);
		if (!stream) return toast('The browser did not allow the microphone');
		const parts = [];
		recorder = new MediaRecorder(stream);
		const limit = setTimeout(() => recorder && recorder.stop(), 25000);
		recorder.ondataavailable = event => parts.push(event.data);
		recorder.onstop = () => {
			clearTimeout(limit);
			stream.getTracks().forEach(track => track.stop());
			const type = recorder.mimeType;
			recorder = null;
			send(new Blob(parts, { type }));
		};
		recorder.start();
		button.textContent = 'Stop and send';
	};
	return [button, volume];
}

/* ---------------- pages ---------------- */

function passwords(view, user) {
	const field = (type, more) => el('input', { type, required: true, ...more });
	const loginForm = (target, title, text, name) => {
		const user = name === undefined ? null : field('text', { value: name, maxLength: 32, pattern: '[A-Za-z0-9._\\-]+', autocapitalize: 'off', spellcheck: false });
		const first = field('password', { autocomplete: 'new-password', minLength: 8 });
		const second = field('password', { autocomplete: 'new-password', minLength: 8 });
		const form = el('form', {}, user ? line('User name', user) : null, line('New password', first), line('Repeat the password', second),
			el('div', { className: 'buttons' }, el('button', { className: 'primary', textContent: 'Change' })));
		form.onsubmit = async event => {
			event.preventDefault();
			if (first.value !== second.value) return toast('The passwords are different');
			const data = { target, password: first.value };
			if (user) data.username = user.value;
			if (!await run(api('set_password.sh', data), target === 'web' ? 'Changed. The browser now asks for the new login' : 'Password changed')) return;
			first.value = second.value = '';
			if (target === 'web') setTimeout(() => location.reload(), 2500);
		};
		card(view, title, el('p', { className: 'note', textContent: text }), form);
	};
	loginForm('web', 'Web login', 'For this page and for Home Assistant, where it has to be changed too.', user);
	loginForm('ssh', 'SSH and FTP password', 'The user name there is always root.');
}

const PAGES = {
	async status(view) {
		const cells = {};
		const table = (title, rows) => card(view, title, ...rows.map(([label, key]) => {
			cells[key] = el('span', { textContent: '…' });
			return line(label, cells[key]);
		}));
		const bar = key => {
			const fill = el('span', {});
			cells[key] = el('span', { textContent: '…' });
			cells[key + '_bar'] = fill;
			return el('div', { className: 'usage' }, el('span', { className: 'bar' }, fill), cells[key]);
		};
		card(view, 'Status', line('CPU', bar('cpu')), line('RAM', bar('ram')));
		table('System', [['Camera Model', 'model'], ['Hostname', 'hostname'], ['Firmware Version', 'fw_version'],
			['Local Time', 'local_time'], ['Uptime', 'up'], ['Load Average', 'load_avg'], ['Free/Total Memory', 'memory'],
			['Swap, used of total (kB)', 'swap'], ['Free Space on the Card', 'free_sd']]);
		table('Network', [['Address', 'local_ip'], ['Netmask', 'netmask'], ['Gateway', 'gateway'], ['MAC', 'mac_addr'],
			['WiFi ESSID', 'wlan_essid'], ['WiFi Quality (0 to 70)', 'wlan_strength']]);
		const update = async () => {
			const s = await api('status.json').catch(() => null);
			if (!view.isConnected) return;
			if (s) {
				const seconds = Math.round(Number(s.uptime));
				s.up = Math.floor(seconds / 86400) + ' d ' + new Date(seconds % 86400 * 1000).toISOString().slice(11, 19);
				s.memory = s.free_memory + '/' + s.total_memory + ' kB';
				s.model = (s.model_suffix || '').replace(/_/g, ' ');
				s.cpu = s.cpu_usage + ' %';
				s.ram = s.memory_usage + ' %';
				for (const [key, cell] of Object.entries(cells)) if (!key.endsWith('_bar')) cell.textContent = s[key] || '-';
				cells.cpu_bar.style.width = Number(s.cpu_usage) + '%';
				cells.ram_bar.style.width = Number(s.memory_usage) + '%';
			}
			setTimeout(update, 5000);
		};
		await update();
	},

	async live(view) {
		/* Fixed by AI (Claude): pictures one after the other; the full video is in the RTSP stream */
		const image = el('img', { className: 'live', alt: 'Camera picture' });
		const trouble = el('p', { className: 'note', hidden: true,
			textContent: 'No picture from the camera. Check that RTSP is on.' });
		const next = () => {
			if (image.isConnected) image.src = 'cgi-bin/snapshot.sh?t=' + Date.now();
		};
		image.onload = () => { trouble.hidden = true; setTimeout(next, 400); };
		image.onerror = () => { trouble.hidden = false; setTimeout(next, 5000); };
		const save = el('button', { type: 'button', textContent: 'Save picture', onclick: savePicture });
		card(view, null, image, trouble, el('div', { className: 'buttons' }, save, listenButton(), ...talkControls()));
		next();

		const move = dir => el('button', { type: 'button', textContent: { up: '▲', down: '▼', left: '◀', right: '▶' }[dir],
			title: dir, onclick: () => run(api('ptz.sh?dir=' + dir + '&time=0.3')) });
		const gap = () => el('span', {});
		const pad = el('div', { className: 'pad' }, gap(), move('up'), gap(), move('left'), gap(), move('right'), gap(), move('down'), gap());
		const presets = ['home', 'left', 'top', 'right', 'bottom'];
		const movement = card(view, 'Movement', pad,
			el('div', { className: 'buttons' }, ...presets.map((name, num) => el('button', { type: 'button',
				textContent: 'Go ' + name, onclick: () => run(api('preset.sh?action=go_preset&num=' + num), 'Done') }))),
			el('div', { className: 'buttons' }, ...presets.map((name, num) => el('button', { type: 'button',
				textContent: 'Save ' + name, onclick: () => run(api('preset.sh', { action: 'set_preset', num }), 'Position saved') }))),
			el('div', { className: 'buttons' }, actionButton('Calibrate motors', 'motor_calibrate')));

		const controls = [['motion_detection', 'Motion detection', 'motion_detection_on', 'motion_detection_off'],
			['recording', 'Record all the time', 'recording_start', 'recording_stop',
				'Videos of one minute on the card, also after a restart. See Events.'],
			['auto_night_mode', 'Automatic night mode', 'auto_night_mode_start', 'auto_night_mode_stop'],
			['night_mode', 'Night mode', 'night_mode_on', 'night_mode_off'],
			['ir_led', 'IR LEDs', 'ir_led_on', 'ir_led_off'],
			['ir_cut', 'IR filter', 'ir_cut_on', 'ir_cut_off'],
			['blue_led', 'Blue LED', 'blue_led_on', 'blue_led_off'],
			['yellow_led', 'Yellow LED', 'yellow_led_on', 'yellow_led_off']];
		const switches = {};
		let busy = 0;
		const refresh = async () => {
			const state = await api('state.sh').catch(() => null);
			/* not while a switch is being used: the answer would be the old state */
			if (state && !busy) for (const [key] of controls) switches[key].set({ on: true, off: false }[state[key]]);
		};
		const control = ([key, label, on, off, text]) => {
			switches[key] = toggle(undefined, async wanted => {
				busy++;
				const done = await run(api('action.sh', { cmd: wanted ? on : off }));
				busy--;
				/* one can change another: night mode also moves the IR LEDs and filter */
				if (done) setTimeout(refresh, 800);
				return done !== null;
			});
			return line(label, switches[key], text);
		};
		card(view, 'Controls', ...controls.map(control));
		const atStart = ['calibrate_on_start', 'Calibrate on start', 'calibrate_on_start_on', 'calibrate_on_start_off',
			'Every time it starts, the camera turns to its ends and then goes to home.'];
		movement.append(control(atStart));
		controls.push(atStart);
		const watch = async () => {
			await refresh();
			setTimeout(() => { if (view.isConnected) watch(); }, 10000);
		};
		watch();
	},

	async events(view) {
		const [data, state] = await Promise.all([run(api('eventsdir.sh')), api('state.sh').catch(() => ({}))]);
		if (!data) return;
		/* Fixed by AI (Claude): stays in sight while the list moves under it. Before, a video
		   from further down played above the edge of the screen. */
		const player = el('video', { controls: true, playsInline: true });
		const title = el('p', { className: 'note' });
		const box = el('div', { className: 'player', hidden: true }, player, title);
		const play = (button, f, url) => {
			list.querySelectorAll('.playing').forEach(item => item.classList.remove('playing'));
			button.classList.add('playing');
			box.hidden = false;
			title.textContent = f.time;
			player.src = url;
			player.load();
			player.play().catch(error => {
				/* another one was chosen before this one began */
				if (error.name === 'AbortError' || !player.src.endsWith(url)) return;
				if (error.name === 'NotAllowedError') title.textContent = f.time + ' - press play';
			});
		};
		player.onerror = () => {
			if (!player.getAttribute('src')) return;
			title.textContent += ' - this browser could not play it (' + (player.error && player.error.message || 'error ' + (player.error || {}).code) + '). Try "Save".';
		};
		const list = el('div', { className: 'thumbs' });
		const all = el('div', { className: 'buttons' });
		const remove = async (question, what, record) => {
			if (!window.confirm(question)) return;
			player.pause();
			player.removeAttribute('src');
			box.hidden = true;
			if (await run(api('eventsfiledel.sh', what), 'Deleted')) await show(record);
		};
		const show = async record => {
			const files = await run(api('eventsfile.sh?dirname=' + encodeURIComponent(record.dirname)));
			if (!files) return;
			/* the last one is gone, and its folder with it */
			if (!files.records.length) {
				view.replaceChildren();
				return PAGES.events(view);
			}
			list.replaceChildren(...files.records.map(f => {
				const base = '/alarm_record/' + record.dirname + '/';
				const picture = el('button', { type: 'button', onclick: () => play(picture, f, base + f.filename) },
					f.thumbfilename ? el('img', { src: base + f.thumbfilename, alt: '', loading: 'lazy' }) : null,
					el('span', { textContent: f.time }));
				return el('div', {}, picture, el('div', { className: 'buttons' },
					el('a', { className: 'button', href: base + f.filename, download: f.filename, textContent: 'Save' }),
					el('button', { type: 'button', className: 'danger', textContent: 'Delete', onclick: () =>
						remove('Delete the video of ' + f.time.replace('Time: ', '') + '?', { file: record.dirname + '/' + f.filename }, record) })));
			}));
			all.replaceChildren(el('button', { type: 'button', className: 'danger', textContent: 'Delete all of these (' + files.records.length + ')', onclick: () =>
				remove('Delete the ' + files.records.length + ' videos of ' + name(record) + '?', { dir: record.dirname }, record) }));
		};
		const name = record => record.datetime.replace('Date: ', '').replace('Time: ', '');
		card(view, 'Videos', data.records.length
			? el('div', { className: 'buttons' }, ...data.records.map(r => el('button', { type: 'button',
				textContent: name(r), onclick: () => show(r) })))
			: el('p', { className: 'note', textContent: 'No videos yet. Turn on "Save videos on the card" in Motion, or "Record all the time" in Live.' }));
		if (state.recording === 'on') view.append(el('p', { className: 'note', textContent: 'The camera records all the time: the videos with a picture have movement.' }));
		card(view, null, box, list, all);
	},

	async rtsp(view) {
		const [system, links] = await Promise.all([run(api('get_configs.sh?conf=system')), api('links.sh').catch(() => ({}))]);
		if (!system) return;
		card(view, 'RTSP', el('p', { className: 'note', textContent: 'The video for Home Assistant, Synology, Shinobi, ZoneMinder and others. Live and motion detection need it too.' }),
			service(system, 'RTSP', 'Enabled', 'Enable or disable the RTSP service.'),
			line('URL', el('span', { textContent: links.high_res_stream || '-' })));
		await settingsForm(view, 'video', 'Video and audio', 'Saving restarts the video stream.');
	},
	motion: view => settingsForm(view, 'motion', 'Motion'),
	async image(view) {
		await settingsForm(view, 'osd', 'Text on the image');
		await settingsForm(view, 'night', 'Night mode');
		await settingsForm(view, 'timelapse', 'Timelapse');
		const state = await api('state.sh').catch(() => ({}));
		card(view, 'Timelapse recording', line('Timelapse', toggle({ on: true, off: false }[state.timelapse], async on =>
			await run(api('action.sh', { cmd: on ? 'timelapse_start' : 'timelapse_stop' })) !== null)));
	},
	async mqtt(view) {
		const system = await run(api('get_configs.sh?conf=system'));
		if (!system) return;
		card(view, 'MQTT', service(system, 'MQTT', 'Enabled', 'Send motion and states to the broker below, and take commands from it.'));
		await settingsForm(view, 'mqtt', 'Broker');
	},

	async configurations(view) {
		const system = await run(api('get_configs.sh?conf=system'));
		if (!system) return;
		const web = service(system, 'HTTPD', 'HTTPD', 'The web server. It stays on, because this page needs it.');
		web.querySelector('input').disabled = true;
		card(view, 'Services', el('p', { className: 'note', textContent: 'A change takes effect at once and is kept after a restart.' }),
			service(system, 'SSHD', 'SSH', 'Enable or disable the SSH server.'),
			service(system, 'FTPD', 'FTP', 'Enable or disable the FTP server. FTP is not encrypted.'),
			service(system, 'TELNETD', 'Telnet', 'WARNING: Telnet is NOT a secure protocol and should be avoided. Enable it only if it is really necessary.'),
			service(system, 'NTPD', 'NTPD', 'Keeps the time right. Recordings, HTTPS and updates need it.'),
			web, el('p', { className: 'note', textContent: 'RTSP and MQTT are turned on in their own pages.' }));
		await settingsForm(view, 'network', 'General',
			'If the Wi-Fi name or password is wrong, the camera brings its own network (dafang-…) back after about a minute. A change to the Wi-Fi applies after a restart.');
		await settingsForm(view, 'storage', 'SD card',
			'When less than this is free, the camera deletes the oldest recordings, pictures and timelapses. It checks every 10 minutes.');
		passwords(view, system.WEB_USER || 'root');
	},

	async update(view) {
		const info = await run(api('fw_upgrade.sh?get=info'));
		const versions = el('p', { className: 'note' });
		const install = el('button', { type: 'button', className: 'primary', textContent: 'Install the update', hidden: true });
		const show = i => {
			const available = i.latest_fw !== i.fw_version;
			versions.textContent = 'Installed: ' + i.fw_version + (available ? '. Available: ' + i.latest_fw : '');
			install.hidden = !available;
		};
		if (info) show(info);
		const check = el('button', { type: 'button', textContent: 'Check for updates', onclick: async () => {
			check.disabled = true;
			const found = await run(api('fw_upgrade.sh', { action: 'check' }));
			check.disabled = false;
			if (!found) return;
			show(found);
			if (found.latest_fw === found.fw_version) toast('Already the newest version');
		} });
		const others = el('button', { type: 'button', textContent: 'Show the versions' });
		const list = el('div', {});
		const buttons = () => [install, check, others, ...list.querySelectorAll('button')];
		const start = async (question, what) => {
			if (!window.confirm(question)) return;
			if (!await run(api('fw_upgrade.sh', { action: 'install', ...what }))) return;
			buttons().forEach(button => { button.disabled = true; });
			const watch = async () => {
				if (!versions.isConnected) return;
				const p = await api('fw_upgrade.sh?get=progress').catch(() => null);
				versions.textContent = p ? p.status : 'Restarting the services';
				if (p && /^Installed/.test(p.status)) {
					install.hidden = true;
					versions.textContent += '. Loading the new page…';
					setTimeout(() => location.reload(), /Reboot/.test(p.status) ? 15000 : 5000);
				} else if (p && /^(Failed|Already)/.test(p.status)) buttons().forEach(button => { button.disabled = false; });
				else setTimeout(watch, 3000);
			};
			watch();
		};
		install.onclick = () => start('Install the update? It takes a few minutes. Your settings are kept.');
		card(view, 'Update', versions, el('div', { className: 'buttons' }, check, install));

		/* Fixed by AI (Claude): any version from GitHub, also an older one */
		others.onclick = async () => {
			others.disabled = true;
			others.textContent = 'Asking GitHub…';
			const found = await run(api('fw_upgrade.sh?get=versions'));
			others.disabled = false;
			others.textContent = 'Show the versions';
			if (!found) return;
			const installed = found.versions.findIndex(v => v.version === found.fw_version);
			list.replaceChildren(...found.versions.map((v, i) => el('div', { className: 'row version' },
				el('span', { textContent: v.version.replace('-dafang', '') + ': ' + v.title }),
				i === installed ? el('span', { className: 'note', textContent: 'Installed' })
					: el('button', { type: 'button', textContent: 'Install', onclick: () => start(
						installed >= 0 && i > installed
							? 'Go back to ' + v.version + '? What was added or fixed after it is lost. Your settings are kept.'
							: 'Install ' + v.version + '? It takes a few minutes. Your settings are kept.', { version: v.version }) }))));
		};
		card(view, 'All versions', el('p', { className: 'note', textContent: 'If a new version gives trouble, install the one from before. The camera needs the internet for this.' }),
			el('div', { className: 'buttons' }, others), list);
	},

	async logs(view) {
		const output = el('pre', { textContent: 'Choose a log.' });
		const names = ['system', 'startup', 'reboot', 'watchdog', 'motion', 'wifi', 'kernel', 'android', 'rtsp', 'processes', 'mounts'];
		const read = async name => {
			const response = await fetch('cgi-bin/logs.sh?name=' + name, { cache: 'no-store' });
			if (!response.ok) throw new Error('Could not read the log ' + name);
			return await response.text() || '(empty)\n';
		};
		// camera-reboot-2026-12-28-2310.txt
		const save = (name, text) => {
			const now = new Date(), two = n => String(n).padStart(2, '0');
			const link = el('a', { href: URL.createObjectURL(new Blob([text], { type: 'text/plain;charset=utf-8' })),
				download: `camera-${name}-${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())}-${two(now.getHours())}${two(now.getMinutes())}.txt` });
			document.body.append(link);
			link.click();
			link.remove();
			setTimeout(() => URL.revokeObjectURL(link.href), 60000);
		};
		let shown = null;
		const one = el('button', { type: 'button', textContent: 'Download this log', disabled: true, onclick: () => save(shown, output.textContent) });
		const all = el('button', { type: 'button', textContent: 'Download all', onclick: async () => {
			all.disabled = true;
			let text = '';
			try {
				// one at a time: the camera has little memory
				for (const name of names) {
					all.textContent = `Reading ${name}…`;
					text += `===== ${name} =====\n${await read(name)}\n`;
				}
				save('logs', text);
			} catch (error) { toast(error.message); }
			all.textContent = 'Download all';
			all.disabled = false;
		} });
		card(view, 'Logs', el('div', { className: 'buttons' }, ...names.map(name => el('button', { type: 'button', textContent: name,
			onclick: async () => {
				try { output.textContent = await read(name); } catch (error) { return toast(error.message); }
				shown = name;
				one.disabled = false;
				one.textContent = `Download ${name}`;
			} }))), output, el('div', { className: 'buttons' }, one, all),
		el('p', { className: 'note', textContent: 'Passwords are hidden, but network names and addresses are not. Look before you post a log in public.' }));
	},

	async reboot(view) {
		card(view, 'Reboot', el('p', { className: 'note', textContent: 'The camera takes about a minute to come back.' }),
			el('div', { className: 'buttons' },
				actionButton('Reboot', 'reboot', { confirm: 'Reboot the camera?', className: 'danger' }),
				actionButton('Shut down', 'shutdown', { confirm: 'Shut the camera down? It has to be unplugged to start again.', className: 'danger' }),
				actionButton('Restart the services', 'restart_services'),
				actionButton('Remount SD card', 'remount_sdcard')));
	}
};

const TITLES = { status: 'Status', live: 'Live', events: 'Events', configurations: 'Configurations', mqtt: 'MQTT', rtsp: 'RTSP',
	motion: 'Motion', image: 'Image', update: 'Update', logs: 'Logs', reboot: 'Reboot' };
/* addresses of the pages before 2.3.0 */
const MOVED = { video: 'rtsp', network: 'configurations', services: 'configurations', maintenance: 'update' };

const nav = document.getElementById('nav');
nav.append(...Object.entries(TITLES).map(([id, text]) => el('a', { href: '#' + id, textContent: text })));

async function render() {
	const asked = location.hash.slice(1);
	const id = PAGES[MOVED[asked] || asked] ? MOVED[asked] || asked : 'status';
	document.body.classList.remove('menu');
	nav.querySelectorAll('a').forEach(a => a.classList.toggle('active', a.hash === '#' + id));
	const view = el('div', {});
	page.replaceChildren(view);
	await PAGES[id](view);
}

document.getElementById('menu').onclick = () => document.body.classList.toggle('menu');
document.getElementById('theme').onclick = () => {
	const theme = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
	document.documentElement.dataset.theme = theme;
	try { localStorage.setItem('theme', theme); } catch (error) { /* private window */ }
};
try { document.documentElement.dataset.theme = localStorage.getItem('theme') || 'light'; } catch (error) { /* private window */ }

window.addEventListener('hashchange', render);
api('status.json').then(s => {
	document.getElementById('warning').hidden = s.default_password !== 'yes';
	document.getElementById('title').textContent = s.hostname;
}).catch(() => {});
render();
