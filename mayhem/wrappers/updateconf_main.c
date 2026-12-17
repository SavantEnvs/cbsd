/*
 * File-input front end for updateconf, which rewrites the file it is given in place and takes a
 * lock file next to it. The input (argv[1]) is copied to a fresh file under $TMPDIR (so the staged
 * input is never modified and each run starts from its own bytes), then updateconf's own main()
 * (compiled with -Dmain=tool_main) runs on the copy with a fixed set of edits: a replace, an append
 * and a new key. The copy and its lock file are removed as soon as the result has been echoed
 * (and at exit, for an exit() inside updateconf). A sanitizer abort or a timeout kill skips both,
 * so each run first deletes copies under $TMPDIR left by earlier runs that are older than
 * STALE_SECS: far beyond any per-input timeout, so no live run's copy is ever touched. Nothing is
 * read from them; this only stops a long campaign from filling $TMPDIR.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <dirent.h>
#include <time.h>
#include <sys/stat.h>

#define PREFIX "updateconf-"
#define STALE_SECS 600

int tool_main(int argc, char **argv);

static char tmpl[4096];
static char lockp[4200];

static void cleanup(void)
{
	if (tmpl[0]) {
		unlink(tmpl);
		snprintf(lockp, sizeof(lockp), "%s.lock", tmpl);
		unlink(lockp);
	}
}

static void sweep_stale(const char *dir)
{
	DIR *d = opendir(dir);
	if (d == NULL)
		return;
	time_t now = time(NULL);
	struct dirent *e;
	char p[4200];
	while ((e = readdir(d)) != NULL) {
		if (strncmp(e->d_name, PREFIX, strlen(PREFIX)) != 0)
			continue;
		struct stat st;
		snprintf(p, sizeof(p), "%s/%s", dir, e->d_name);
		if (lstat(p, &st) == 0 && S_ISREG(st.st_mode) && st.st_uid == getuid() &&
		    now - st.st_mtime > STALE_SECS)
			unlink(p);
	}
	closedir(d);
}

int main(int argc, char **argv)
{
	if (argc < 2) {
		fprintf(stderr, "usage: %s <input file>\n", argv[0]);
		return 2;
	}
	const char *dir = getenv("TMPDIR");
	if (dir == NULL || *dir == '\0')
		dir = "/tmp";
	sweep_stale(dir);
	snprintf(tmpl, sizeof(tmpl), "%s/" PREFIX "XXXXXX", dir);
	int fd = mkstemp(tmpl);
	if (fd < 0) {
		perror("mkstemp");
		tmpl[0] = '\0';
		return 2;
	}
	atexit(cleanup);
	FILE *in = fopen(argv[1], "rb");
	if (in == NULL) {
		perror(argv[1]);
		return 2;
	}
	char buf[8192];
	size_t n;
	while ((n = fread(buf, 1, sizeof(buf), in)) > 0) {
		if (write(fd, buf, n) != (ssize_t)n) {
			perror("write");
			return 2;
		}
	}
	fclose(in);
	close(fd);
	char *args[] = { argv[0], tmpl, "jname=fuzzjail", "ip4_addr+=10.0.0.2",
		"newkey=\"a b\"", NULL };
	int rc = tool_main(5, args);
	/* updateconf prints nothing of the result: echo the rewritten file so it is observable. */
	FILE *out = fopen(tmpl, "rb");
	if (out != NULL) {
		while ((n = fread(buf, 1, sizeof(buf), out)) > 0)
			fwrite(buf, 1, n, stdout);
		fclose(out);
	}
	cleanup();
	tmpl[0] = '\0';
	return rc;
}
