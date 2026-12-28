/* rtsptalk - adds two-way audio to the camera's RTSP server.
 * Fixed by AI (Claude).
 *
 * Usage: rtsptalk <listen port> <RTSP server port> <volume 0-100>
 *
 * The RTSP server of the Dafang only sends. This program stands in front of it
 * and passes everything through (RTSP over TCP). To clients that ask for it
 * (ONVIF Profile T, "Require: www.onvif.org/ver20/backchannel", such as go2rtc
 * in Home Assistant) it also offers a track that the client sends: G.711 sound
 * at 8000 Hz, which is played on the speaker with audioplay.
 *
 * One process per client. The login is that of the RTSP server: the talk track
 * can only be used after the server has accepted a DESCRIBE.
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define MAX_CLIENTS 6
#define BUF_SIZE (96 * 1024)
#define MAX_HEAD 8192
#define TRACK "talkback"
#define SPEAKER_LOCK "/tmp/speaker.lock"
#define RATE 8000
#define TICK 50 /* ms */

static const char *volume = "60";
static int server_port, listen_port;
static volatile sig_atomic_t stop;

static long now_ms(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (long)(t.tv_sec % 1000000) * 1000 + t.tv_nsec / 1000000;
}

static int send_all(int fd, const void *data, size_t n)
{
	const char *p = data;
	while (n) {
		ssize_t w = send(fd, p, n, MSG_NOSIGNAL);
		if (w < 0 && errno == EINTR) continue;
		if (w <= 0) return -1;
		p += w;
		n -= (size_t)w;
	}
	return 0;
}

/* ---- speaker ------------------------------------------------------------ */

static struct {
	int fd, lock;
	pid_t pid;
	long last_sound, last_write;
	int16_t half[RATE]; /* samples waiting to be written */
} speaker = { .fd = -1, .lock = -1 };

static void speaker_open(void)
{
	int p[2];

	speaker.lock = open(SPEAKER_LOCK, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
	if (speaker.lock < 0) return;
	if (flock(speaker.lock, LOCK_EX | LOCK_NB) || pipe2(p, O_CLOEXEC)) {
		close(speaker.lock);
		speaker.lock = -1;
		return; /* somebody else is talking: tried again with the next packet */
	}
	fcntl(p[1], F_SETPIPE_SZ, 4096); /* 0.25 s: what does not fit is dropped, so the delay cannot grow */
	speaker.pid = fork();
	if (speaker.pid == 0) {
		int null = open("/dev/null", O_WRONLY);
		dup2(p[0], 0);
		dup2(null, 1);
		dup2(null, 2);
		execlp("audioplay", "audioplay", "/proc/self/fd/0", volume, (char *)NULL);
		_exit(127);
	}
	close(p[0]);
	if (speaker.pid < 0) {
		close(p[1]);
		close(speaker.lock);
		speaker.lock = -1;
		return;
	}
	fcntl(p[1], F_SETFL, O_NONBLOCK);
	speaker.fd = p[1];
}

static void speaker_write(const int16_t *s, int count)
{
	/* writes of up to 4096 bytes to a pipe are all or nothing */
	while (count > 0) {
		int n = count > 1024 ? 1024 : count;
		if (write(speaker.fd, s, (size_t)n * 2) < 0 && errno == EPIPE) {
			close(speaker.fd);
			speaker.fd = -1;
			waitpid(speaker.pid, NULL, 0);
			close(speaker.lock);
			speaker.lock = -1;
			return;
		}
		s += n;
		count -= n;
	}
	speaker.last_write = now_ms();
}

static void speaker_close(void)
{
	static const int16_t silence[RATE / 10];
	int i;

	if (speaker.fd < 0) return;
	/* audioplay stops up to a second before the end of what it was given */
	fcntl(speaker.fd, F_SETFL, 0);
	alarm(5);
	for (i = 0; i < 12; i++)
		if (write(speaker.fd, silence, sizeof silence) < 0) break;
	close(speaker.fd);
	speaker.fd = -1;
	for (i = 0; i < 30 && waitpid(speaker.pid, NULL, WNOHANG) == 0; i++) usleep(100000);
	if (i == 30) {
		kill(speaker.pid, SIGKILL);
		waitpid(speaker.pid, NULL, 0);
	}
	alarm(0);
	close(speaker.lock);
	speaker.lock = -1;
}

static int16_t from_ulaw(uint8_t u)
{
	int t;
	u = (uint8_t)~u;
	t = (((u & 15) << 3) + 132) << ((u & 0x70) >> 4);
	return (int16_t)(u & 0x80 ? 132 - t : t - 132);
}

static int16_t from_alaw(uint8_t a)
{
	int t, seg;
	a ^= 0x55;
	t = (a & 15) << 4;
	seg = (a & 0x70) >> 4;
	t += seg ? 0x108 : 8;
	if (seg > 1) t <<= seg - 1;
	return (int16_t)(a & 0x80 ? t : -t);
}

static void speaker_rtp(const uint8_t *d, int n)
{
	int16_t out[2048];
	int head, i, type;

	if (n < 12 || d[0] >> 6 != 2) return;
	head = 12 + 4 * (d[0] & 15);
	if (d[0] & 0x10) {
		if (n < head + 4) return;
		head += 4 + 4 * (d[head + 2] << 8 | d[head + 3]);
	}
	if (d[0] & 0x20) n -= d[n - 1];
	type = d[1] & 0x7f;
	if (n <= head || (type != 0 && type != 8)) return;
	d += head;
	n -= head;
	if (n > (int)(sizeof out / sizeof *out)) n = sizeof out / sizeof *out;
	for (i = 0; i < n; i++) out[i] = type ? from_alaw(d[i]) : from_ulaw(d[i]);
	if (speaker.fd < 0) speaker_open();
	speaker.last_sound = now_ms();
	if (speaker.fd >= 0) speaker_write(out, n);
}

/* keeps the speaker fed during short gaps, and lets go of it after long ones */
static void speaker_tick(void)
{
	static const int16_t silence[RATE * TICK / 1000];
	long now = now_ms();

	if (speaker.fd < 0) return;
	if (now - speaker.last_sound > 5000) speaker_close();
	else if (now - speaker.last_write >= 200) {
		speaker_write(silence, RATE * TICK / 1000);
		if (speaker.fd >= 0) speaker.last_write = now - 200 + TICK;
	}
}

/* ---- RTSP --------------------------------------------------------------- */

struct side {
	int fd;
	size_t len;
	uint8_t buf[BUF_SIZE];
};

static struct side client, server;
static char origin[80];       /* host:port that the client uses */
static char server_name[32];  /* 127.0.0.1:port, as the server calls itself */
static char session[80];      /* session of the server */
static char own_session[24];  /* session made here, for a client that only talks */
static int described_cseq = -1, authorised, talk_channel = -1;

/* value of a header into out; returns 0 when it is missing */
static int header(const char *head, const char *name, char *out, size_t size)
{
	size_t n = strlen(name);
	const char *p = strstr(head, "\r\n");

	for (; p && p[2]; p = strstr(p + 2, "\r\n")) {
		if (!strncasecmp(p + 2, name, n) && p[2 + n] == ':') {
			const char *v = p + 3 + n, *e = strstr(v, "\r\n");
			while (*v == ' ') v++;
			if (!e || (size_t)(e - v) >= size) return 0;
			memcpy(out, v, (size_t)(e - v));
			out[e - v] = 0;
			return 1;
		}
	}
	return 0;
}

static void drop_header(char *head, const char *name)
{
	size_t n = strlen(name);
	char *p = strstr(head, "\r\n");

	while (p && p[2]) {
		char *e = strstr(p + 2, "\r\n");
		if (e && !strncasecmp(p + 2, name, n) && p[2 + n] == ':') memmove(p, e, strlen(e) + 1);
		else p = e;
	}
}

/* replaces every "from"; the buffer holds size bytes */
static void replace(char *s, size_t size, const char *from, const char *to)
{
	size_t a = strlen(from), b = strlen(to);
	char *p = s;

	if (!a) return;
	while ((p = strstr(p, from))) {
		if (strlen(s) - a + b >= size) return;
		memmove(p + b, p + a, strlen(p + a) + 1);
		memcpy(p, to, b);
		p += b;
	}
}

static int reply(const char *cseq, const char *status, const char *more)
{
	char out[512];
	int n = snprintf(out, sizeof out, "RTSP/1.0 %s\r\nCSeq: %s\r\n%s\r\n", status, cseq, more);
	return send_all(client.fd, out, (size_t)n);
}

static int setup_talk(const char *head, const char *cseq)
{
	char transport[256], more[320];
	const char *p;
	int rtp;

	if (!authorised) return reply(cseq, "401 Unauthorized", "");
	if (!header(head, "Transport", transport, sizeof transport) || !strstr(transport, "RTP/AVP/TCP"))
		return reply(cseq, "461 Unsupported Transport", "");
	p = strstr(transport, "interleaved=");
	rtp = p ? atoi(p + 12) : 0;
	if (rtp < 0 || rtp > 254) return reply(cseq, "400 Bad Request", "");
	talk_channel = rtp;
	if (!session[0] && !own_session[0]) snprintf(own_session, sizeof own_session, "T%08lX%05d", (unsigned long)now_ms(), (int)getpid());
	snprintf(more, sizeof more, "Transport: RTP/AVP/TCP;unicast;interleaved=%d-%d\r\nSession: %s;timeout=65\r\n",
		rtp, rtp + 1, session[0] ? session : own_session);
	return reply(cseq, "200 OK", more);
}

/* a request from the client: head ends with an empty line */
static int request(char *head, size_t size, const uint8_t *body, size_t body_len)
{
	char method[24] = "", url[1024] = "", cseq[24] = "0", transport[256];
	int talk;

	if (sscanf(head, "%23s %1023s", method, url) != 2) return -1;
	header(head, "CSeq", cseq, sizeof cseq);
	if (strspn(cseq, "0123456789") != strlen(cseq)) return -1;

	if (!strncasecmp(url, "rtsp://", 7)) {
		char *h = url + 7, *at, *e = h + strcspn(h, "/");
		*e = 0;
		at = strrchr(h, '@');
		if (at) h = at + 1;
		if (strlen(h) < sizeof origin - 6) snprintf(origin, sizeof origin, strchr(h, ':') ? "%s" : "%s:554", h);
		*e = '/';
	}

	talk = 0;
	if (!strcmp(method, "DESCRIBE")) {
		char need[128];
		described_cseq = atoi(cseq);
		if (header(head, "Require", need, sizeof need) && strstr(need, "backchannel")) described_cseq |= 1 << 30;
	} else if (!strcmp(method, "SETUP")) {
		size_t n = strlen(url);
		while (n && url[n - 1] == '/') url[--n] = 0;
		talk = n > sizeof TRACK && !strcmp(url + n - (sizeof TRACK - 1), TRACK);
		if (talk) return setup_talk(head, cseq);
		/* the server would send UDP to this program instead of the client */
		if (header(head, "Transport", transport, sizeof transport) && !strstr(transport, "RTP/AVP/TCP"))
			return reply(cseq, "461 Unsupported Transport", "");
	} else if (own_session[0] && !session[0] && strcmp(method, "OPTIONS")) {
		/* only talking: the server knows nothing of this session */
		char more[80];
		snprintf(more, sizeof more, "Session: %s\r\n", own_session);
		if (!strcmp(method, "TEARDOWN")) stop = 1;
		return reply(cseq, "200 OK", more);
	}

	drop_header(head, "Require");
	if (own_session[0]) {
		if (session[0]) replace(head, size, own_session, session);
		else drop_header(head, "Session");
	}
	if (send_all(server.fd, head, strlen(head))) return -1;
	return body_len ? send_all(server.fd, body, body_len) : 0;
}

/* an answer from the server */
static int answer(char *head, size_t size, const uint8_t *body, size_t body_len)
{
	static const char track[] = "m=audio 0 RTP/AVP 0 8\r\nc=IN IP4 0.0.0.0\r\na=rtpmap:0 PCMU/8000\r\n"
		"a=rtpmap:8 PCMA/8000\r\na=control:" TRACK "\r\na=sendonly\r\n";
	char value[128], *end;
	int code = 0, add = 0;

	sscanf(head, "RTSP/1.0 %d", &code);
	if (code == 200 && header(head, "Session", value, sizeof value)) {
		value[strcspn(value, "; ")] = 0;
		if (strlen(value) < sizeof session) strcpy(session, value);
		if (own_session[0]) replace(head, size, session, own_session);
	}
	if (code == 200 && described_cseq >= 0 && header(head, "CSeq", value, sizeof value) &&
	    atoi(value) == (described_cseq & ~(1 << 30))) {
		authorised = 1;
		add = described_cseq >> 30 & 1;
		described_cseq = -1;
	}
	if (origin[0]) replace(head, size, server_name, origin);
	if (add) {
		drop_header(head, "Content-Length");
		end = strstr(head, "\r\n\r\n");
		if (!end || strlen(head) + 40 >= size) return -1;
		sprintf(end, "\r\nContent-Length: %u\r\n\r\n", (unsigned)(body_len + sizeof track - 1));
	}
	if (send_all(client.fd, head, strlen(head))) return -1;
	if (body_len && send_all(client.fd, body, body_len)) return -1;
	return add ? send_all(client.fd, track, sizeof track - 1) : 0;
}

/* handles the complete messages in the buffer of one side; -1 = give up */
static int messages(struct side *s)
{
	size_t at = 0;
	int from_client = s == &client;

	while (at < s->len) {
		uint8_t *p = s->buf + at;
		size_t left = s->len - at, total;

		if (p[0] == '$') { /* sound, video or RTCP inside the connection */
			if (left < 4) break;
			total = 4 + (size_t)(p[2] << 8 | p[3]);
			if (left < total) break;
			if (from_client && talk_channel >= 0 && p[1] == talk_channel) speaker_rtp(p + 4, (int)total - 4);
			else if (from_client && talk_channel >= 0 && p[1] == talk_channel + 1) { /* its RTCP */ }
			else if (send_all(from_client ? server.fd : client.fd, p, total)) return -1;
		} else {
			char head[MAX_HEAD + 512], value[24];
			uint8_t *e = memmem(p, left < MAX_HEAD ? left : MAX_HEAD, "\r\n\r\n", 4);
			long body = 0;
			size_t n;

			if (p[0] == '\r' || p[0] == '\n') { at++; continue; }
			if (!e) {
				if (left >= MAX_HEAD) return -1;
				break;
			}
			n = (size_t)(e - p) + 4;
			memcpy(head, p, n);
			head[n] = 0;
			if (strlen(head) != n) return -1;
			if (header(head, "Content-Length", value, sizeof value)) body = strtol(value, NULL, 10);
			if (body < 0 || body > 65536) return -1;
			total = n + (size_t)body;
			if (left < total) break;
			if ((from_client ? request : answer)(head, sizeof head, p + n, (size_t)body)) return -1;
		}
		at += total;
	}
	memmove(s->buf, s->buf + at, s->len - at);
	s->len -= at;
	return s->len == BUF_SIZE ? -1 : 0;
}

static int tune(int fd)
{
	struct timeval t = { 15, 0 };
	int one = 1;
	setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
	setsockopt(fd, SOL_SOCKET, SO_KEEPALIVE, &one, sizeof one);
	return setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &t, sizeof t);
}

static void on_signal(int n) { (void)n; stop = 1; }

static void serve(int fd)
{
	struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)server_port) };
	struct side *sides[2] = { &client, &server };

	a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	client.fd = fd;
	server.fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
	if (server.fd < 0 || connect(server.fd, (struct sockaddr *)&a, sizeof a)) return;
	snprintf(server_name, sizeof server_name, "127.0.0.1:%d", server_port);
	tune(client.fd);
	tune(server.fd);

	while (!stop) {
		struct pollfd p[2] = { { client.fd, POLLIN, 0 }, { server.fd, POLLIN, 0 } };
		int i, n = poll(p, 2, speaker.fd >= 0 ? TICK : -1);
		if (n < 0 && errno != EINTR) break;
		for (i = 0; i < 2 && n > 0; i++) {
			ssize_t r;
			if (!p[i].revents) continue;
			r = recv(sides[i]->fd, sides[i]->buf + sides[i]->len, BUF_SIZE - sides[i]->len, 0);
			if (r < 0 && errno == EINTR) continue;
			if (r <= 0) { stop = 1; break; }
			sides[i]->len += (size_t)r;
			if (messages(sides[i])) { stop = 1; break; }
		}
		speaker_tick();
	}
	close(server.fd);
	shutdown(client.fd, SHUT_RDWR);
	speaker_close();
}

int main(int argc, char **argv)
{
	struct sockaddr_in a = { .sin_family = AF_INET };
	struct sigaction sa = { .sa_handler = on_signal };
	int one = 1, fd, clients = 0;

	if (argc != 4 || (listen_port = atoi(argv[1])) < 1 || (server_port = atoi(argv[2])) < 1) {
		fprintf(stderr, "Usage: %s <listen port> <RTSP server port> <volume>\n", argv[0]);
		return 1;
	}
	volume = argv[3];
	/* a process group of its own, because stopping sends the signal to the whole group */
	if (setsid() < 0) setpgid(0, 0);
	signal(SIGPIPE, SIG_IGN);
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGINT, &sa, NULL);

	fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
	a.sin_port = htons((uint16_t)listen_port);
	if (fd < 0 || bind(fd, (struct sockaddr *)&a, sizeof a) || listen(fd, 8)) {
		perror("rtsptalk");
		return 1;
	}
	while (!stop) {
		struct pollfd p = { fd, POLLIN, 0 };
		int c;
		while (clients > 0 && waitpid(-1, NULL, WNOHANG) > 0) clients--;
		if (poll(&p, 1, 1000) <= 0) continue;
		c = accept4(fd, NULL, NULL, SOCK_CLOEXEC);
		if (c < 0) continue;
		if (clients < MAX_CLIENTS) {
			pid_t pid = fork();
			if (pid == 0) {
				close(fd);
				serve(c);
				_exit(0);
			}
			if (pid > 0) clients++;
		}
		close(c);
	}
	signal(SIGTERM, SIG_IGN);
	kill(0, SIGTERM);
	return 0;
}
