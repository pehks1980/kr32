#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <stdbool.h>

bool is_quit(char *command)
{
    const char *str = "quit";
    if (strcmp(str, command) == 0) {
        return true;
    }
    return false;
}

void normalize_input(char *buffer, int count)
{
    int read_position;
    int write_position;
    char value;

    read_position = 0;
    write_position = 0;
    // Compact in place, removing line endings and applying terminal erase keys.
    while (read_position < count) {
        value = buffer[read_position];
        if (value == 8) {
            if (write_position > 0) {
                write_position = write_position - 1;
            }
        } else if (value == 127) {
            if (write_position > 0) {
                write_position = write_position - 1;
            }
        } else if (value != 10) {
            if (value != 13) {
                buffer[write_position] = value;
                write_position = write_position + 1;
            }
        }
        read_position = read_position + 1;
    }
    buffer[write_position] = 0;
}

int decode_escape(int value)
{
    if (value == 'n') {
        return 10;
    }
    if (value == 'r') {
        return 13;
    }
    if (value == 't') {
        return 9;
    }
    return value;
}

void start_argument(
    char *line,
    char **arguments,
    int write_position,
    int *argument_count
)
{
    arguments[*argument_count] = &line[write_position];
    *argument_count = *argument_count + 1;
}

void parse_command(char *line, char **arguments)
{
    int read_position;
    int write_position;
    int argument_count;
    int quote;
    bool active;
    int value;
    bool in_argument;

    read_position = 0;
    write_position = 0;
    argument_count = 0;
    quote = 0;
    active = true;
    in_argument = false;

    // Build argv in place; quote delimiters are removed and adjacent quoted
    // and unquoted text remains part of the same argument.
    // The caller reserves a ninth slot for the terminating NULL.
    while (active) {
        value = line[read_position];
        if (value == 0) {
            active = false;
        } else if (argument_count >= 8) {
            active = false;
        } else if (quote != 0) {
            if (value == quote) {
                quote = 0;
                read_position = read_position + 1;
            } else if (value == 92) {
                read_position = read_position + 1;
                value = line[read_position];
                if (value == 0) {
                    active = false;
                } else {
                    // Backslash escapes the next character, translating n/r/t.
                    line[write_position] = decode_escape(value);
                    write_position = write_position + 1;
                    read_position = read_position + 1;
                }
            } else {
                line[write_position] = value;
                write_position = write_position + 1;
                read_position = read_position + 1;
            }
        } else if (value == 32) {
            if (in_argument) {
                line[write_position] = 0;
                write_position = write_position + 1;
                in_argument = false;
            }
            read_position = read_position + 1;
        } else if (value == 34) {
            if (!in_argument) {
                start_argument(
                    line,
                    arguments,
                    write_position,
                    &argument_count
                );
                in_argument = true;
            }
            quote = value;
            read_position = read_position + 1;
        } else if (value == 39) {
            if (!in_argument) {
                start_argument(
                    line,
                    arguments,
                    write_position,
                    &argument_count
                );
                in_argument = true;
            }
            quote = value;
            read_position = read_position + 1;
        } else if (value == 92) {
            if (!in_argument) {
                start_argument(
                    line,
                    arguments,
                    write_position,
                    &argument_count
                );
                in_argument = true;
            }
            read_position = read_position + 1;
            value = line[read_position];
            if (value == 0) {
                active = false;
            } else {
                line[write_position] = decode_escape(value);
                write_position = write_position + 1;
                read_position = read_position + 1;
            }
        } else {
            if (!in_argument) {
                start_argument(
                    line,
                    arguments,
                    write_position,
                    &argument_count
                );
                in_argument = true;
            }
            line[write_position] = value;
            write_position = write_position + 1;
            read_position = read_position + 1;
        }
    }

    if (in_argument) {
        line[write_position] = 0;
    }
    arguments[argument_count] = 0;
}

int main(void)
{
    char input[128];
    char *arguments[9];
    int bytes_read;
    int child_pid;
    bool running;

    running = true;
    while (running) {
        printf("$ \r");
        // read line from user input (stdin)
        bytes_read = read(0, input, 127);
        // null terminate the input string
        if (bytes_read <= 0) {
            running = false;
        } else {
            // null terminate the input string
            input[bytes_read] = 0;
            // normalize the input to remove carriage returns, line feeds, and backspaces
            normalize_input(input, bytes_read);
            // parse the input into arguments
            if (input[0] != 0) {
                // parse the input into arguments like /bin/ls -l /home/user
                // args[0] = "/bin/ls"
                // args[1] = "-l"
                // args[2] = "/home/user"
                // args[3] = NULL (arguments)
                parse_command(input, arguments);
                // check if the command is "quit" to exit the shell
                if (is_quit(input)) {
                    running = false;
                } else {
                    // fork a child process to execute the command
                    child_pid = fork();
                    if (child_pid == 0) {
                        // in the child process, execute the command using execve
                        execve(input, arguments, 0);
                        printf("EXECVE ERR\n");
                        running = false;
                    } else if (child_pid < 0) {
                        // fork failed
                        printf("FORK ERR\n");
                    } else if (waitpid(0 - 1, 0) < 0) {
                        // waitpid failed waitpid runs in the parent process with -1
                        // to wait for the child process to finish
                        printf("WAIT ERR\n");
                    }
                }
            }
        }
    }
    // exit the shell to init 1
    return 0;
}
