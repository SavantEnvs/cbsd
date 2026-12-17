/*
 * File-input front end for a tool that reads its data from stdin (sipcalc `-a -`).
 * The tool's own main() is compiled with -Dmain=tool_main; this main points stdin at the
 * input file (argv[1]) and calls it with the fixed argument list the tool documents.
 */
#include <stdio.h>

int tool_main(int argc, char **argv);

int main(int argc, char **argv)
{
	if (argc < 2) {
		fprintf(stderr, "usage: %s <input file>\n", argv[0]);
		return 2;
	}
	if (freopen(argv[1], "r", stdin) == NULL) {
		perror(argv[1]);
		return 2;
	}
	char *args[] = { argv[0], "-a", "-", NULL };
	return tool_main(3, args);
}
