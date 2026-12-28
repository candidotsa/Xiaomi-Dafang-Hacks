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
		['AUDIOFORMAT', 'Audio format', ['OFF', 'OPUS', 'MP3', 'PCM', 'PCMU'].map(v => [v, v])],
		['AUDIOINBR', 'Sample rate in', rates],
		['AUDIOOUTBR', 'Sample rate out', rates],
		['HWVOLUME', 'Hardware volume (-1 to 120)', 'number'],
		['SWVOLUME', 'Software volume (-1 to 1000)', 'number'],
		['FILTER', 'Noise filter (0 to 6)', 'number'],
		['HIGHPASSFILTER', 'High pass filter', [['ON', 'On'], ['OFF', 'Off'], ['true', 'On (true)'], ['false', 'Off (false)']]],
		['AECFILTER', 'Echo cancellation', [['ON', 'On'], ['OFF', 'Off'], ['true', 'On (true)'], ['false', 'Off (false)']]],
		['TALK', 'Talk from Home Assistant (port 8555)', [['ON', 'On'], ['OFF', 'Off']]],
		['TALKVOLUME', 'Talk volume (0 to 100)', 'number']
	],
	motion: [
		['motion_detection', 'Motion detection', onOff],
		['motion_sensitivity', 'Sensitivity', [['0', 'Very low'], ['1', 'Low'], ['2', 'Moderate'], ['3', 'High'], ['4', 'Very high']]],
		['motion_tracking', 'Follow the movement', onOff],
		['region_of_interest', 'Region (x0,y0,x1,y1)', 'text'],
		['motion_indicator_color', 'Indicator colour (-1 = none, 0 to 7)', 'number'],
		['motion_timeout', 'Timeout (-1 = default)', 'number'],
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
		['dropbox_snapshot', 'Dropbox: send pictures', yesNo],
		['dropbox_video', 'Dropbox: send videos', yesNo],
		['dropbox_token', 'Dropbox token', 'secret'],
		['dropbox_stills_dir', 'Dropbox picture folder', 'text'],
		['dropbox_videos_dir', 'Dropbox video folder', 'text'],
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
		['HOSTNAME', 'Camera name', 'text'],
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
		if (await run(api('set_configs.sh?conf=' + name, changed), 'Saved')) {
			inputs.forEach(item => { item.initial = item.input.value; });
		}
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

const PAGES = {
	async status(view) {
		const s = await run(api('status.json'));
		if (!s) return;
		const rows = [['Name', 'hostname'], ['Model', 'model_suffix'], ['Version', 'fw_version'], ['IP address', 'local_ip'],
			['MAC address', 'mac_addr'], ['Wi-Fi network', 'wlan_essid'], ['Wi-Fi quality (0 to 70)', 'wlan_strength'],
			['Free space on the card', 'free_sd'], ['Uptime (s)', 'uptime'], ['Load', 'load_avg'],
			['Free memory (kB)', 'free_memory'], ['Swap, used of total (kB)', 'swap'], ['Time', 'local_time']];
		card(view, 'Status', ...rows.map(([label, key]) =>
			el('div', { className: 'row' }, el('span', { textContent: label }), el('span', { textContent: s[key] || '-' }))));
	},

	async live(view) {
		/* Fixed by AI (Claude): pictures one after the other; the full video is in the RTSP stream */
		const image = el('img', { className: 'live', alt: 'Camera picture' });
		const trouble = el('p', { className: 'note', hidden: true,
			textContent: 'No picture from the camera. Check that "rtsp" is running in Services.' });
		const next = () => {
			if (image.isConnected) image.src = 'cgi-bin/snapshot.sh?t=' + Date.now();
		};
		image.onload = () => { trouble.hidden = true; setTimeout(next, 400); };
		image.onerror = () => { trouble.hidden = false; setTimeout(next, 5000); };
		const save = el('button', { type: 'button', textContent: 'Save picture', onclick: savePicture });
		card(view, null, image, trouble, el('div', { className: 'buttons' }, save, ...talkControls()));
		next();

		const move = dir => el('button', { type: 'button', textContent: { up: '▲', down: '▼', left: '◀', right: '▶' }[dir],
			title: dir, onclick: () => run(api('ptz.sh?dir=' + dir + '&time=0.3')) });
		const gap = () => el('span', {});
		const pad = el('div', { className: 'pad' }, gap(), move('up'), gap(), move('left'), gap(), move('right'), gap(), move('down'), gap());
		const presets = ['home', 'left', 'top', 'right', 'bottom'];
		card(view, 'Movement', pad,
			el('div', { className: 'buttons' }, ...presets.map((name, num) => el('button', { type: 'button',
				textContent: 'Go ' + name, onclick: () => run(api('preset.sh?action=go_preset&num=' + num), 'Done') }))),
			el('div', { className: 'buttons' }, ...presets.map((name, num) => el('button', { type: 'button',
				textContent: 'Save ' + name, onclick: () => run(api('preset.sh', { action: 'set_preset', num }), 'Position saved') }))));

		const pair = (label, on, off) => el('div', { className: 'row' }, el('span', { textContent: label }),
			el('span', { className: 'buttons' }, actionButton('On', on), actionButton('Off', off)));
		card(view, 'Controls',
			pair('Night mode', 'night_mode_on', 'night_mode_off'),
			pair('Automatic night mode', 'auto_night_mode_start', 'auto_night_mode_stop'),
			pair('Motion detection', 'motion_detection_on', 'motion_detection_off'),
			pair('Recording', 'recording_start', 'recording_stop'),
			pair('IR LEDs', 'ir_led_on', 'ir_led_off'),
			pair('IR filter', 'ir_cut_on', 'ir_cut_off'),
			pair('Blue LED', 'blue_led_on', 'blue_led_off'),
			pair('Yellow LED', 'yellow_led_on', 'yellow_led_off'));
	},

	async events(view) {
		const data = await run(api('eventsdir.sh'));
		if (!data) return;
		const player = el('video', { controls: true, hidden: true });
		const list = el('div', { className: 'thumbs' });
		const show = async record => {
			const files = await run(api('eventsfile.sh?dirname=' + encodeURIComponent(record.dirname)));
			if (!files) return;
			list.replaceChildren(...files.records.map(f => {
				const base = '/alarm_record/' + record.dirname + '/';
				return el('button', { type: 'button', onclick: () => { player.hidden = false; player.src = base + f.filename; player.play(); } },
					f.thumbfilename ? el('img', { src: base + f.thumbfilename, alt: '', loading: 'lazy' }) : null,
					el('span', { textContent: f.time }));
			}));
		};
		card(view, 'Motion videos', data.records.length
			? el('div', { className: 'buttons' }, ...data.records.map(r => el('button', { type: 'button',
				textContent: r.datetime.replace('Date: ', '').replace('Time: ', ''), onclick: () => show(r) })))
			: el('p', { className: 'note', textContent: 'No videos yet. Turn on "Save videos on the card" in Motion.' }));
		card(view, null, player, list);
	},

	video: view => settingsForm(view, 'video', 'Video and audio', 'Saving restarts the video stream.'),
	motion: view => settingsForm(view, 'motion', 'Motion'),
	async image(view) {
		await settingsForm(view, 'osd', 'Text on the image');
		await settingsForm(view, 'night', 'Night mode');
		await settingsForm(view, 'timelapse', 'Timelapse');
		card(view, null, el('div', { className: 'buttons' }, actionButton('Start timelapse', 'timelapse_start'),
			actionButton('Stop timelapse', 'timelapse_stop')));
	},
	mqtt: view => settingsForm(view, 'mqtt', 'MQTT'),
	network: view => settingsForm(view, 'network', 'Network and time',
		'If the Wi-Fi name or password is wrong, the camera brings its own network (dafang-…) back after about a minute. Changes to Wi-Fi and SSH apply after a restart.'),

	async services(view) {
		const data = await run(api('service.sh'));
		if (!data) return;
		const change = async (name, action) => {
			if (await run(api('service.sh', { name, action }), 'Done')) render();
		};
		card(view, 'Services', ...data.services.map(s => el('div', { className: 'row' },
			el('span', { textContent: s.name + (s.running === 'yes' ? ' (running)' : '') }),
			el('span', { className: 'buttons' },
				el('button', { type: 'button', textContent: 'Start', onclick: () => change(s.name, 'start') }),
				s.name === 'lighttpd' ? null : el('button', { type: 'button', textContent: 'Stop', onclick: () => change(s.name, 'stop') }),
				s.name === 'lighttpd' && s.autostart === 'yes' ? null : el('button', { type: 'button',
					textContent: s.autostart === 'yes' ? 'Autostart: on' : 'Autostart: off',
					onclick: () => change(s.name, s.autostart === 'yes' ? 'disable' : 'enable') })))));
	},

	async maintenance(view) {
		const passwordForm = (target, title) => {
			const first = el('input', { type: 'password', autocomplete: 'new-password', minLength: 8, required: true, placeholder: 'New password' });
			const second = el('input', { type: 'password', autocomplete: 'new-password', minLength: 8, required: true, placeholder: 'Repeat it' });
			const form = el('form', {}, el('div', { className: 'row' }, first, second), el('button', { className: 'primary', textContent: 'Change' }));
			form.onsubmit = async event => {
				event.preventDefault();
				if (first.value !== second.value) return toast('The passwords are different');
				if (await run(api('set_password.sh', { target, password: first.value }), 'Password changed')) form.reset();
			};
			card(view, title, form);
		};
		passwordForm('web', 'Web password (user root)');
		passwordForm('ssh', 'SSH password (user root)');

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
		install.onclick = async () => {
			if (!window.confirm('Install the update? It takes a few minutes and the camera restarts by itself. Your settings are kept.')) return;
			if (!await run(api('fw_upgrade.sh', { action: 'install' }))) return;
			install.disabled = check.disabled = true;
			const watch = async () => {
				if (!versions.isConnected) return;
				const p = await api('fw_upgrade.sh?get=progress').catch(() => null);
				versions.textContent = p ? p.status : 'The camera is restarting. Reload this page in two minutes.';
				if (p && /^(Failed|Already)/.test(p.status)) install.disabled = check.disabled = false;
				else setTimeout(watch, 3000);
			};
			watch();
		};
		card(view, 'Update', versions, el('div', { className: 'buttons' }, check, install));

		const output = el('pre', {});
		const names = ['system', 'startup', 'kernel', 'android', 'rtsp', 'processes', 'mounts'];
		card(view, 'Logs', el('div', { className: 'buttons' }, ...names.map(name => el('button', { type: 'button', textContent: name,
			onclick: async () => {
				const response = await fetch('cgi-bin/logs.sh?name=' + name, { cache: 'no-store' });
				output.textContent = await response.text();
			} }))), output);

		card(view, 'Camera', el('div', { className: 'buttons' },
			actionButton('Calibrate motors', 'motor_calibrate'),
			actionButton('Remount SD card', 'remount_sdcard'),
			actionButton('Restart', 'reboot', { confirm: 'Restart the camera?', className: 'danger' }),
			actionButton('Shut down', 'shutdown', { confirm: 'Shut the camera down? It has to be unplugged to start again.', className: 'danger' })));
	}
};

const TITLES = { status: 'Status', live: 'Live', events: 'Events', video: 'Video', motion: 'Motion', image: 'Image',
	mqtt: 'MQTT', network: 'Network', services: 'Services', maintenance: 'Maintenance' };

const nav = document.getElementById('nav');
nav.append(...Object.entries(TITLES).map(([id, text]) => el('a', { href: '#' + id, textContent: text })));

async function render() {
	const id = PAGES[location.hash.slice(1)] ? location.hash.slice(1) : 'status';
	nav.querySelectorAll('a').forEach(a => a.classList.toggle('active', a.hash === '#' + id));
	const view = el('div', {});
	page.replaceChildren(view);
	await PAGES[id](view);
}

document.getElementById('theme').onclick = () => {
	const theme = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
	document.documentElement.dataset.theme = theme;
	try { localStorage.setItem('theme', theme); } catch (error) { /* private window */ }
};
try { document.documentElement.dataset.theme = localStorage.getItem('theme') || 'dark'; } catch (error) { /* private window */ }

window.addEventListener('hashchange', render);
api('status.json').then(s => {
	document.getElementById('warning').hidden = s.default_password !== 'yes';
	document.getElementById('title').textContent = s.hostname;
}).catch(() => {});
render();
