/* recorder - records the camera's RTSP stream all the time, in videos of one
 * minute, the way the Yi cameras do.
 *
 * Usage: recorder <folder> <sample rate of the sound, 0: none> <RTSP address>
 *
 * avconv receives the stream and converts the sound to AAC. It would cut the
 * videos too, but damages the first pictures when it waits for the sound, and its
 * videos do not start at zero. So it gives video and sound apart, as FLV, and this
 * program writes them as MP4: <folder>/YYYY-MM-DD/HH/YYYY-MM-DD_HH-MM-SS.mp4.
 * A video starts at the first full picture of each minute of the clock.
 *
 * The video being written is <folder>/tmp.mp4.tmp, so nobody finds half a video.
 * /run/recorder.block exists while it records. When there was a movement,
 * detectionOn.sh leaves a picture in /tmp/recorder.jpg, which gets the name of the
 * video: in the list of events, the videos with a picture have movement.
 *
 * Ends with 3 when the stream is closed, 5 when it stops without being closed, 6
 * when there was no video at all, 4 when it cannot write, 0 when told to end.
 *
 * Made by AI (Claude).
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef AVCONV
#define AVCONV "/system/sdcard/bin/avconv"
#endif
#define RUNNING "/run/recorder.block"
#define ERRORS "/run/recorder.avconv"  /* why avconv stopped */
#define PICTURE "/tmp/recorder.jpg"
#define FIRST_DATA_MS 40000   /* avconv may take long to start */
#define NO_DATA_MS 15000
#define MAX_BLOCK_MS 90000    /* if the clock goes back */
#define LATE_SOUND_MS 3000
#define MAX_SAMPLES 16384
#define MAX_TAG (4 << 20)

struct sample { uint32_t offset, size, time; int key; };

struct track {
	struct sample *s;
	int n;
	uint8_t head[512];        /* avcC, or the AAC configuration */
	int headlen;
};

struct block {
	int fd;
	uint32_t pos;             /* where the next sample goes */
	uint32_t start;           /* stream time of the first picture */
	time_t clock;
	char tmp[256];
	struct track video, sound;
};

/* one FLV stream from avconv */
struct input {
	int fd;
	uint8_t *buf;
	size_t have, size;
	int header;
};

static struct block *cur, *old;
static struct track video, sound; /* only their configuration is used */
static int width, height, rate, turn;
static const char *folder;
static volatile sig_atomic_t stop;

static void on_signal(int sig) { (void)sig; stop = 1; }

static void say(const char *what) {
	fprintf(stderr, "recorder: %s%s%s\n", what, errno ? ": " : "", errno ? strerror(errno) : "");
}

static int64_t now_ms(void) {
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

/* ---- picture size, from the SPS ------------------------------------------ */

struct bits { const uint8_t *p; int n, at; };

static unsigned bit(struct bits *b) {
	if (b->at >= b->n * 8) return 0;
	unsigned v = b->p[b->at / 8] >> (7 - b->at % 8) & 1;
	b->at++;
	return v;
}

static unsigned bits(struct bits *b, int n) {
	unsigned v = 0;
	while (n-- > 0) v = v << 1 | bit(b);
	return v;
}

static unsigned ue(struct bits *b) {
	int zeros = 0;
	while (!bit(b) && zeros < 31 && b->at < b->n * 8) zeros++;
	return (1u << zeros) - 1 + bits(b, zeros);
}

static int se(struct bits *b) {
	unsigned v = ue(b);
	return v & 1 ? (int)(v / 2 + 1) : -(int)(v / 2);
}

static void picture_size(const uint8_t *sps, int len) {
	uint8_t raw[256];
	int n = 0, chroma = 1, i, j;
	for (i = 1; i < len && n < (int)sizeof raw; i++) {
		if (i > 2 && sps[i] == 3 && !sps[i - 1] && !sps[i - 2]) continue;
		raw[n++] = sps[i];
	}
	struct bits b = { raw, n, 0 };
	int profile = bits(&b, 8);
	bits(&b, 16);
	ue(&b);
	if (profile == 100 || profile == 110 || profile == 122 || profile == 244 || profile == 44) {
		chroma = ue(&b);
		if (chroma == 3) bit(&b);
		ue(&b); ue(&b); bit(&b);
		if (bit(&b))
			for (i = 0; i < (chroma == 3 ? 12 : 8); i++)
				if (bit(&b)) {
					int last = 8, next = 8;
					for (j = 0; j < (i < 6 ? 16 : 64); j++) {
						if (next) next = (int)(((int64_t)last + se(&b) + 256) % 256);
						if (next) last = next;
					}
				}
	}
	ue(&b);
	i = ue(&b);
	if (i == 0) ue(&b);
	else if (i == 1) {
		bit(&b); se(&b); se(&b);
		for (j = ue(&b); j > 0 && b.at < b.n * 8; j--) se(&b);
	}
	ue(&b); bit(&b);
	/* 64 bits: a damaged SPS can have any number here */
	int64_t w = ((int64_t)ue(&b) + 1) * 16, h = (int64_t)ue(&b) + 1;
	int frame = bit(&b);
	h *= 16 * (2 - frame);
	if (!frame) bit(&b);
	bit(&b);
	if (bit(&b)) {
		int64_t l = ue(&b), r = ue(&b), t = ue(&b), o = ue(&b);
		w -= (l + r) * (chroma == 3 ? 1 : 2);
		h -= (t + o) * (chroma == 1 ? 2 : 1) * (2 - frame);
	}
	if (w >= 16 && w <= 8192 && h >= 16 && h <= 8192) { width = w; height = h; }
}

/* ---- MP4 ----------------------------------------------------------------- */

static uint8_t *box;
static size_t boxlen, boxsize;

static void put(const void *p, size_t n) {
	if (boxlen + n > boxsize) {
		boxsize = (boxlen + n) * 2 + 4096;
		if (!(box = realloc(box, boxsize))) { say("no memory"); exit(4); }
	}
	if (p) memcpy(box + boxlen, p, n); else memset(box + boxlen, 0, n);
	boxlen += n;
}

static void p32(uint32_t v) { uint8_t b[4] = { v >> 24, v >> 16, v >> 8, v }; put(b, 4); }
static void p16(unsigned v) { uint8_t b[2] = { v >> 8, v }; put(b, 2); }
static void p8(unsigned v) { uint8_t b = v; put(&b, 1); }
static void set32(size_t at, uint32_t v) { box[at] = v >> 24; box[at + 1] = v >> 16; box[at + 2] = v >> 8; box[at + 3] = v; }
static size_t begin(const char *name) { size_t at = boxlen; p32(0); put(name, 4); return at; }
static void end(size_t at) { set32(at, boxlen - at); }

static void matrix(void) {
	static const uint32_t m[9] = { 0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000 };
	for (int i = 0; i < 9; i++) p32(m[i]);
}

/* the time each sample lasts; the last one lasts as long as the one before */
static uint32_t lasts(const struct track *t, int i) {
	uint32_t d;
	if (i + 1 < t->n) d = t->s[i + 1].time - t->s[i].time;
	else if (i > 0) d = t->s[i].time - t->s[i - 1].time;
	else d = 66;
	return d > 60000 ? 1 : d;
}

static uint32_t length(const struct track *t) {
	return t->n ? t->s[t->n - 1].time - t->s[0].time + lasts(t, t->n - 1) : 0;
}

static void write_track(const struct block *b, const struct track *t, int id, uint32_t when) {
	int is_video = t == &b->video, i;
	uint32_t late = t->s[0].time - b->start, len = length(t);
	if (late > 60000) late = 0;
	size_t trak = begin("trak"), x, y, z, st;
	x = begin("tkhd"); p32(7); p32(when); p32(when); p32(id); p32(0); p32(len + late);
	p32(0); p32(0); p16(0); p16(0); p16(is_video ? 0 : 0x100); p16(0); matrix();
	p32(is_video ? width << 16 : 0); p32(is_video ? height << 16 : 0); end(x);
	if (late) { /* the sound starts a little after the picture */
		x = begin("edts"); y = begin("elst"); p32(0); p32(2);
		p32(late); p32(0xffffffff); p32(0x10000);
		p32(len); p32(0); p32(0x10000); end(y); end(x);
	}
	x = begin("mdia");
	y = begin("mdhd"); p32(0); p32(when); p32(when); p32(1000); p32(len); p16(0x55c4); p16(0); end(y);
	y = begin("hdlr"); p32(0); p32(0); put(is_video ? "vide" : "soun", 4); put(NULL, 12);
	put(is_video ? "video" : "sound", 6); end(y);
	y = begin("minf");
	if (is_video) { z = begin("vmhd"); p32(1); put(NULL, 8); end(z); }
	else { z = begin("smhd"); p32(0); p32(0); end(z); }
	z = begin("dinf"); st = begin("dref"); p32(0); p32(1);
	{ size_t u = begin("url "); p32(1); end(u); } end(st); end(z);
	z = begin("stbl");
	st = begin("stsd"); p32(0); p32(1);
	if (is_video) {
		size_t e = begin("avc1"), c;
		put(NULL, 6); p16(1); put(NULL, 16); p16(width); p16(height); p32(0x480000); p32(0x480000);
		p32(0); p16(1); put(NULL, 32); p16(24); p16(0xffff);
		c = begin("avcC"); put(t->head, t->headlen); end(c); end(e);
	} else {
		size_t e = begin("mp4a"), c;
		put(NULL, 6); p16(1); put(NULL, 8); p16(1); p16(16); p32(0); p32((uint32_t)rate << 16);
		c = begin("esds"); p32(0);
		p8(3); p8(23 + t->headlen); p16(id); p8(0);
		p8(4); p8(15 + t->headlen); p8(0x40); p8(0x15); p8(0); p16(0); p32(64000); p32(32000);
		p8(5); p8(t->headlen); put(t->head, t->headlen);
		p8(6); p8(1); p8(2); end(c); end(e);
	}
	end(st);
	st = begin("stts"); p32(0);
	size_t count = boxlen;
	uint32_t runs = 0, run = 0, last = 0;
	p32(0);
	for (i = 0; i < t->n; i++) {
		uint32_t d = lasts(t, i);
		if (run && d == last) { run++; continue; }
		if (run) { p32(run); p32(last); runs++; }
		run = 1; last = d;
	}
	p32(run); p32(last); set32(count, runs + 1); end(st);
	if (is_video) {
		uint32_t keys = 0;
		st = begin("stss"); p32(0); count = boxlen; p32(0);
		for (i = 0; i < t->n; i++) if (t->s[i].key) { p32(i + 1); keys++; }
		set32(count, keys); end(st);
	}
	st = begin("stsc"); p32(0); p32(1); p32(1); p32(1); p32(1); end(st);
	st = begin("stsz"); p32(0); p32(0); p32(t->n); for (i = 0; i < t->n; i++) p32(t->s[i].size); end(st);
	st = begin("stco"); p32(0); p32(t->n); for (i = 0; i < t->n; i++) p32(t->s[i].offset); end(st);
	end(z); end(y); end(x); end(trak);
}

static int write_all(int fd, const void *p, size_t n) {
	const uint8_t *q = p;
	while (n) {
		ssize_t w = write(fd, q, n);
		if (w < 0 && errno == EINTR) continue;
		if (w <= 0) return -1;
		q += w; n -= w;
	}
	return 0;
}

static void copy_picture(const char *to) {
	char b[4096];
	ssize_t n;
	int in = open(PICTURE, O_RDONLY | O_CLOEXEC), out;
	if (in < 0) return;
	if ((out = open(to, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644)) >= 0) {
		while ((n = read(in, b, sizeof b)) > 0) if (write_all(out, b, n)) break;
		close(out);
	}
	close(in);
	unlink(PICTURE);
}

static void drop(struct block *b) {
	if (b->fd >= 0) close(b->fd);
	free(b->video.s); free(b->sound.s); free(b);
}

/* writes the index and gives the video its name */
static int finish(struct block *b) {
	int r = -1;
	uint32_t len = length(&b->video), slen = b->sound.n ? length(&b->sound) : 0;
	uint8_t size[4];
	if (b->video.n < 2) { unlink(b->tmp); drop(b); return 0; }
	uint32_t when = (uint32_t)b->clock + 2082844800u;
	boxlen = 0;
	size_t moov = begin("moov"), x = begin("mvhd");
	p32(0); p32(when); p32(when); p32(1000); p32(len > slen ? len : slen); p32(0x10000); p16(0x100);
	put(NULL, 10); matrix(); put(NULL, 24); p32(3); end(x);
	write_track(b, &b->video, 1, when);
	if (b->sound.n && b->sound.headlen) write_track(b, &b->sound, 2, when);
	end(moov);
	/* the data starts after ftyp, which has 24 bytes */
	uint32_t n = b->pos - 24;
	size[0] = n >> 24; size[1] = n >> 16; size[2] = n >> 8; size[3] = n;
	if (!write_all(b->fd, box, boxlen) && pwrite(b->fd, size, 4, 24) == 4) r = 0;
	if (close(b->fd)) r = -1;
	b->fd = -1;
	if (!r) {
		char dir[300], name[400];
		struct stat s;
		struct tm t;
		time_t c = b->clock;
		for (int i = 0; ; i++, c++) { /* the hour that comes twice in October */
			localtime_r(&c, &t);
			int d = snprintf(dir, sizeof dir, "%s/", folder);
			strftime(dir + d, sizeof dir - d, "%Y-%m-%d", &t);
			mkdir(dir, 0755);
			strftime(dir + strlen(dir), sizeof dir - strlen(dir), "/%H", &t);
			mkdir(dir, 0755);
			d = snprintf(name, sizeof name, "%s/", dir);
			strftime(name + d, sizeof name - d - 4, "%Y-%m-%d_%H-%M-%S", &t);
			strcat(name, ".mp4");
			if (i == 59 || stat(name, &s)) break;
		}
		r = rename(b->tmp, name);
		if (!r) { strcpy(strrchr(name, '.'), ".jpg"); copy_picture(name); }
	}
	if (r) { say("could not write the video"); unlink(b->tmp); }
	drop(b);
	return r;
}

static struct block *open_block(uint32_t start) {
	static const uint8_t head[32] = "\0\0\0\x18" "ftypisom\0\0\2\0isomavc1\0\0\0\0mdat";
	struct block *b = calloc(1, sizeof *b);
	if (!b) return NULL;
	b->fd = -1;
	b->video.s = malloc(MAX_SAMPLES * sizeof(struct sample));
	b->sound.s = malloc(MAX_SAMPLES * sizeof(struct sample));
	/* two, because the late sound of a video comes when the next has begun */
	snprintf(b->tmp, sizeof b->tmp, "%s/tmp%s.mp4.tmp", folder, turn++ & 1 ? "2" : "");
	b->fd = open(b->tmp, O_RDWR | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
	if (!b->video.s || !b->sound.s || b->fd < 0 || write_all(b->fd, head, 32)) {
		say("could not create the video");
		drop(b);
		return NULL;
	}
	b->pos = 32;
	b->start = start;
	b->clock = time(NULL);
	memcpy(b->video.head, video.head, b->video.headlen = video.headlen);
	memcpy(b->sound.head, sound.head, b->sound.headlen = sound.headlen);
	int fd = open(RUNNING, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
	if (fd >= 0) { futimens(fd, NULL); close(fd); }
	return b;
}

static int add(struct block *b, struct track *t, const uint8_t *p, uint32_t n, uint32_t time, int key) {
	if (t->n >= MAX_SAMPLES) return 0;
	if (write_all(b->fd, p, n)) { say("could not write"); return -1; }
	/* time never goes back in a video */
	if (t->n && (int32_t)(time - t->s[t->n - 1].time) < 1) time = t->s[t->n - 1].time + 1;
	t->s[t->n++] = (struct sample){ b->pos, n, time, key };
	b->pos += n;
	return 0;
}

/* ---- what comes from avconv ---------------------------------------------- */

static int has_key(const uint8_t *p, uint32_t n) {
	while (n > 4) {
		uint32_t len = (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3];
		if ((p[4] & 31) == 5) return 1;
		if (len > n - 4) return 0;
		p += 4 + len; n -= 4 + len;
	}
	return 0;
}

static int got_video(const uint8_t *p, uint32_t n, uint32_t at) {
	if (n < 6 || (p[0] & 15) != 7) return 0;
	if (p[1] == 0) {
		n -= 5; p += 5;
		if (n > sizeof video.head || n < 9) return 0;
		memcpy(video.head, p, video.headlen = n);
		picture_size(p + 8, p[6] << 8 | p[7]);
		return 0;
	}
	if (p[1] != 1 || !video.headlen || !width) return 0;
	p += 5; n -= 5;
	int key = has_key(p, n);
	if (key && cur) {
		uint32_t len = at - cur->start;
		if ((len > 1500 && time(NULL) / 60 != cur->clock / 60) || len > MAX_BLOCK_MS) {
			if (old && finish(old)) { old = NULL; return -1; }
			old = cur;
			cur = NULL;
		}
	}
	if (!cur) {
		if (!key) return 0;
		if (!(cur = open_block(at))) return -1;
	}
	return add(cur, &cur->video, p, n, at, key);
}

static int got_sound(const uint8_t *p, uint32_t n, uint32_t time) {
	if (n < 3 || p[0] >> 4 != 10) return 0;
	if (p[1] == 0) {
		if (n - 2 > 64) return 0;
		memcpy(sound.head, p + 2, sound.headlen = n - 2);
		if (cur && !cur->sound.n) memcpy(cur->sound.head, sound.head, cur->sound.headlen = sound.headlen);
		return 0;
	}
	struct block *b = cur;
	if (old) {
		if (cur && (int32_t)(time - cur->start) >= 0) {
			int r = finish(old);
			old = NULL;
			if (r) return -1;
		} else b = old;
	}
	/* before the first picture */
	if (!b || (int32_t)(time - b->start) < 0) return 0;
	return add(b, &b->sound, p + 2, n - 2, time, 1);
}

/* 1: data, 0: end of the stream, -1: could not write */
static int take(struct input *in, int is_video) {
	if (in->size - in->have < 65536) {
		uint8_t *q = in->size > MAX_TAG * 2 ? NULL : realloc(in->buf, in->size * 2 + 131072);
		if (!q) return 0;
		in->buf = q; in->size = in->size * 2 + 131072;
	}
	ssize_t r = read(in->fd, in->buf + in->have, in->size - in->have);
	if (r < 0 && (errno == EINTR || errno == EAGAIN)) return 1;
	if (r <= 0) return 0;
	in->have += r;
	size_t at = 0;
	if (!in->header) {
		if (in->have < 13) return 1;
		if (memcmp(in->buf, "FLV", 3)) return 0;
		in->header = 1;
		at = 13;
	}
	while (in->have - at >= 11) {
		const uint8_t *t = in->buf + at;
		uint32_t n = t[1] << 16 | t[2] << 8 | t[3];
		uint32_t time = t[4] << 16 | t[5] << 8 | t[6] | (uint32_t)t[7] << 24;
		if (n > MAX_TAG) return 0;
		if (in->have - at < 11 + n + 4) break;
		if (is_video && t[0] == 9 && got_video(t + 11, n, time)) return -1;
		if (!is_video && t[0] == 8 && got_sound(t + 11, n, time)) return -1;
		at += 11 + n + 4;
	}
	memmove(in->buf, in->buf + at, in->have - at);
	in->have -= at;
	return 1;
}

int main(int argc, char **argv) {
	if (argc != 4) {
		fprintf(stderr, "Usage: recorder <folder> <sample rate of the sound, 0: none> <RTSP address>\n");
		return 1;
	}
	folder = argv[1];
	rate = atoi(argv[2]);
	if (strlen(folder) > 200) return 1;
	int v[2], a[2], result = 3, status;
	if (pipe2(v, O_CLOEXEC) || pipe2(a, O_CLOEXEC)) { say("pipe"); return 1; }
	/* the card stops for a while now and then: room for some seconds of video */
	fcntl(v[1], F_SETPIPE_SZ, 1 << 20);
	struct sigaction sa = { .sa_handler = on_signal };
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGINT, &sa, NULL);
	signal(SIGPIPE, SIG_IGN);
	umask(022);

	pid_t child = fork();
	if (child < 0) { say("fork"); return 1; }
	if (!child) {
		const char *args[48];
		int n = 0;
		prctl(PR_SET_PDEATHSIG, SIGKILL);
		signal(SIGTERM, SIG_DFL);
		signal(SIGINT, SIG_DFL);
		signal(SIGPIPE, SIG_DFL);
		/* first out of the way of 3 and 4 */
		int vo = fcntl(v[1], F_DUPFD, 10), ao = fcntl(a[1], F_DUPFD, 10), null = open("/dev/null", O_RDWR);
		dup2(null, 0); dup2(null, 1);
		/* in memory, so it must not grow for days */
		int log = open(ERRORS, O_WRONLY | O_CREAT | O_TRUNC, 0600);
		struct rlimit most = { 32768, 32768 };
		setrlimit(RLIMIT_FSIZE, &most);
		signal(SIGXFSZ, SIG_IGN);
		dup2(log < 0 ? null : log, 2);
		dup2(vo, 3); dup2(ao, 4); close(vo); close(ao);
#define ARG(s) args[n++] = (s)
		ARG("avconv"); ARG("-loglevel"); ARG("error"); ARG("-rtsp_transport"); ARG("tcp"); ARG("-analyzeduration"); ARG("1000000");
		ARG("-i"); ARG(argv[3]);
		ARG("-map"); ARG("0:v"); ARG("-c:v"); ARG("copy"); ARG("-f"); ARG("flv"); ARG("-y"); ARG("pipe:3");
		if (rate) {
			ARG("-map"); ARG("0:a"); ARG("-c:a"); ARG("aac"); ARG("-strict"); ARG("experimental");
			ARG("-b:a"); ARG(rate > 8000 ? "32k" : "24k"); ARG("-ar"); ARG(argv[2]); ARG("-ac"); ARG("1");
			ARG("-f"); ARG("flv"); ARG("-y"); ARG("pipe:4");
		}
		ARG(NULL);
		execv(AVCONV, (char **)args);
		_exit(127);
	}
	close(v[1]);
	close(a[1]);
	struct input vi = { .fd = v[0] }, ai = { .fd = a[0] };
	int64_t last = now_ms(), cut = 0;
	int limit = FIRST_DATA_MS, sound_on = rate != 0;
	while (!stop) {
		struct pollfd p[2] = { { v[0], POLLIN, 0 }, { sound_on ? a[0] : -1, POLLIN, 0 } };
		int r = poll(p, 2, 1000);
		int64_t now = now_ms();
		errno = 0;
		if (r > 0 && p[1].revents) {
			r = take(&ai, 0);
			if (r < 0) { result = 4; break; }
			if (!r) sound_on = 0;
		}
		if (p[0].revents) {
			r = take(&vi, 1);
			if (r < 0) { result = 4; break; }
			if (!r) { result = limit == FIRST_DATA_MS ? 6 : 3; say("the stream was closed"); break; }
			last = now;
			limit = NO_DATA_MS;
		} else if (now - last > limit) { result = 5; say("the stream stopped"); break; }
		if (!old) cut = now;
		else if (now - cut > LATE_SOUND_MS) {
			r = finish(old);
			old = NULL;
			if (r) { result = 4; break; }
		}
	}
	if (stop) result = 0;
	unlink(RUNNING);
	kill(child, SIGKILL);
	waitpid(child, &status, 0);
	if (old && finish(old)) result = 4;
	if (cur && finish(cur)) result = 4;
	return result;
}
