/*
 * File-input front end for cbsdsh. cbsdsh only runs a script FILE that is executable and found
 * through CIX_PATH (options.c procargs), which a staged fuzz input never is, but it reads a script
 * from stdin like any sh when given no operand. This main points stdin at the input file (argv[1])
 * and calls cbsdsh's own main() (main.o with `main` renamed to tool_main by objcopy) with the
 * remaining arguments, e.g. `cbsdsh <file> -n` parses the script without executing it.
 */
#include <stdio.h>

int tool_main(int argc, char **argv);

int main(int argc, char **argv)
{
	if (argc < 2) {
		fprintf(stderr, "usage: %s <script file> [sh options]\n", argv[0]);
		return 2;
	}
	if (freopen(argv[1], "r", stdin) == NULL) {
		perror(argv[1]);
		return 2;
	}
	argv[1] = argv[0];
	return tool_main(argc - 1, argv + 1);
}
