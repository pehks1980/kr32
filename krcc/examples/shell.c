#include "kr32.h"

int is_quit(char *command)
{
    if (command[0] != 'q') {
        return 0;
    }
    if (command[1] != 'u') {
        return 0;
    }
    if (command[2] != 'i') {
        return 0;
    }
    if (command[3] != 't') {
        return 0;
    }
    if (command[4] == 0) {
        return 1;
    }
    return 0;
}

void normalize_input(char *buffer, int count)
{
    int read_position;
    int write_position;
    char value;

    read_position = 0;
    write_position = 0;
    while (read_position < count) {
        value = buffer[read_position];
        if (value == 10) {
            read_position = read_position + 1;
        } else if (value == 13) {
            read_position = read_position + 1;
        } else if (value == 8) {
            if (write_position > 0) {
                write_position = write_position - 1;
            }
            read_position = read_position + 1;
        } else if (value == 127) {
            if (write_position > 0) {
                write_position = write_position - 1;
            }
            read_position = read_position + 1;
        } else {
            buffer[write_position] = value;
            write_position = write_position + 1;
            read_position = read_position + 1;
        }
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
    int active;
    int value;
    int in_argument;

    read_position = 0;
    write_position = 0;
    argument_count = 0;
    quote = 0;
    active = 1;
    in_argument = 0;

    while (active == 1) {
        value = line[read_position];
        if (value == 0) {
            active = 0;
        } else if (argument_count >= 8) {
            active = 0;
        } else if (quote == 0) {
            if (value == 32) {
                if (in_argument == 1) {
                    line[write_position] = 0;
                    write_position = write_position + 1;
                    in_argument = 0;
                }
                read_position = read_position + 1;
            } else if (value == 34) {
                if (in_argument == 0) {
                    start_argument(
                        line,
                        arguments,
                        write_position,
                        &argument_count
                    );
                    in_argument = 1;
                }
                quote = 34;
                read_position = read_position + 1;
            } else if (value == 39) {
                if (in_argument == 0) {
                    start_argument(
                        line,
                        arguments,
                        write_position,
                        &argument_count
                    );
                    in_argument = 1;
                }
                quote = 39;
                read_position = read_position + 1;
            } else if (value == 92) {
                if (in_argument == 0) {
                    start_argument(
                        line,
                        arguments,
                        write_position,
                        &argument_count
                    );
                    in_argument = 1;
                }
                read_position = read_position + 1;
                value = line[read_position];
                if (value == 0) {
                    active = 0;
                } else {
                    line[write_position] = decode_escape(value);
                    write_position = write_position + 1;
                    read_position = read_position + 1;
                }
            } else {
                if (in_argument == 0) {
                    start_argument(
                        line,
                        arguments,
                        write_position,
                        &argument_count
                    );
                    in_argument = 1;
                }
                line[write_position] = value;
                write_position = write_position + 1;
                read_position = read_position + 1;
            }
        } else if (value == quote) {
            quote = 0;
            read_position = read_position + 1;
        } else if (value == 92) {
            read_position = read_position + 1;
            value = line[read_position];
            if (value == 0) {
                active = 0;
            } else {
                line[write_position] = decode_escape(value);
                write_position = write_position + 1;
                read_position = read_position + 1;
            }
        } else {
            line[write_position] = value;
            write_position = write_position + 1;
            read_position = read_position + 1;
        }
    }

    if (in_argument == 1) {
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
    int running;

    running = 1;
    while (running == 1) {
        printf("$ \r");
        bytes_read = read(0, input, 127);
        if (bytes_read <= 0) {
            running = 0;
        } else {
            input[bytes_read] = 0;
            normalize_input(input, bytes_read);
            if (input[0] != 0) {
                parse_command(input, arguments);
                if (is_quit(input) == 1) {
                    running = 0;
                } else {
                    child_pid = fork();
                    if (child_pid == 0) {
                        execve(input, arguments, 0);
                        printf("EXECVE ERR\n");
                        running = 0;
                    } else if (child_pid < 0) {
                        printf("FORK ERR\n");
                    } else if (waitpid(0 - 1, 0) < 0) {
                        printf("WAIT ERR\n");
                    }
                }
            }
        }
    }

    return 0;
}
