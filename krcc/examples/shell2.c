#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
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
        } else if (value != '\n') {
            if (value != '\r') {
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
        return '\n';
    }
    if (value == 'r') {
        return '\r';
    }
    if (value == 't') {
        return '\t';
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

// Parse a command line into arguments, handling quotes and escape sequences.
// examples of command lines:
//   echo hello world
//   echo "hello world" 
//   echo 'hello world' 
//   /bin/echo "helll" 1234
//   input *line 
//   output *arguments, which is an array of pointers to the arguments in the line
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
            } else if (value == '\\') {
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
                line[write_position] = value;
                write_position = write_position + 1;
                read_position = read_position + 1;
            }
        } else if (value == ' ') {
            if (in_argument) {
                line[write_position] = 0;
                write_position = write_position + 1;
                in_argument = false;
            }
            read_position = read_position + 1;
        } else if (value == '"') {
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
        } else if (value == '\'') {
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
        } else if (value == '\\') {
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

int scan_pipeline(char *line, int *pipe_position)
{
    int read_position;
    int quote;
    int pipe_count;
    int value;

    read_position = 0;
    quote = 0;
    pipe_count = 0;
    *pipe_position = -1;

    while (line[read_position] != 0) {
        value = line[read_position];
        if (value == '\\') {
            if (line[read_position + 1] != 0) {
                read_position = read_position + 2;
            } else {
                read_position = read_position + 1;
            }
        } else if (quote != 0) {
            if (value == quote) {
                quote = 0;
            }
            read_position = read_position + 1;
        } else if (value == '"') {
            quote = value;
            read_position = read_position + 1;
        } else if (value == '\'') {
            quote = value;
            read_position = read_position + 1;
        } else if (value == '<') {
            return -1;
        } else if (value == '>') {
            return -1;
        } else if (value == '|') {
            if (pipe_count != 0) {
                return -1;
            }
            *pipe_position = read_position;
            pipe_count = 1;
            read_position = read_position + 1;
        } else {
            read_position = read_position + 1;
        }
    }

    return pipe_count;
}

int scan_redirection(char *line, int *operator_position, bool *append)
{
    int read_position;
    int quote;
    int value;
    bool found;

    read_position = 0;
    quote = 0;
    found = false;
    *operator_position = -1;
    *append = false;

    while (line[read_position] != 0) {
        value = line[read_position];
        if (value == '\\') {
            if (line[read_position + 1] != 0) {
                read_position = read_position + 2;
            } else {
                read_position = read_position + 1;
            }
        } else if (quote != 0) {
            if (value == quote) {
                quote = 0;
            }
            read_position = read_position + 1;
        } else if (value == '"') {
            quote = value;
            read_position = read_position + 1;
        } else if (value == '\'') {
            quote = value;
            read_position = read_position + 1;
        } else if (value == '<') {
            return -1;
        } else if (value == '>') {
            if (found) {
                return -1;
            }
            found = true;
            *operator_position = read_position;
            if (line[read_position + 1] == '>') {
                *append = true;
                read_position = read_position + 2;
            } else {
                read_position = read_position + 1;
            }
        } else {
            read_position = read_position + 1;
        }
    }

    return found;
}

int parse_redirection(
    char *line,
    char **redirect_path,
    bool *append
)
{
    int operator_position;
    int result;
    int operator_length;
    int command_position;
    char *target_arguments[9];

    *redirect_path = 0;
    *append = false;
    result = scan_redirection(line, &operator_position, append);
    if (result < 0) {
        return -1;
    }
    if (result == 0) {
        return 0;
    }

    operator_length = 1;
    if (*append) {
        operator_length = 2;
    }
    line[operator_position] = 0;
    command_position = 0;
    while (line[command_position] == ' ') {
        command_position = command_position + 1;
    }
    if (line[command_position] == 0) {
        return -1;
    }
    parse_command(&line[operator_position + operator_length], target_arguments);
    if (target_arguments[0] == 0) {
        return -1;
    }
    if (target_arguments[1] != 0) {
        return -1;
    }
    *redirect_path = target_arguments[0];
    return 1;
}

int parse_pipeline(
    char *line,
    char **left_arguments,
    char **right_arguments
)
{
    int pipe_position;
    int result;

    result = scan_pipeline(line, &pipe_position);
    if (result != 1) {
        return result;
    }

    line[pipe_position] = 0;
    parse_command(line, left_arguments);
    parse_command(&line[pipe_position + 1], right_arguments);
    if (left_arguments[0] == 0) {
        return -1;
    }
    if (right_arguments[0] == 0) {
        return -1;
    }

    return 1;
}

int redirect_stdout(char *path, bool append)
{
    int flags;
    int descriptor;

    flags = 0x15; /* O_WRONLY | O_CREATE | O_TRUNC */
    if (append) {
        flags = 0x19; /* O_WRONLY | O_CREATE | O_APPEND */
    }
    descriptor = open(path, flags);
    if (descriptor < 0) {
        return -1;
    }
    if (dup2(descriptor, 1) < 0) {
        close(descriptor);
        return -1;
    }
    if (close(descriptor) < 0) {
        return -1;
    }
    return 0;
}

void execute_command(char **arguments, char *redirect_path, bool append)
{
    int child_pid;

    child_pid = fork();
    if (child_pid < 0) {
        printf("FORK ERR\n");
    } else if (child_pid == 0) {
        if (redirect_path != 0) {
            if (redirect_stdout(redirect_path, append) < 0) {
                printf("REDIRECT ERR\n");
                exit(1);
            }
        }
        execve(arguments[0], arguments, 0);
        printf("EXECVE ERR\n");
        exit(1);
    } else if (waitpid(child_pid, 0) < 0) {
        printf("COMMAND WAIT ERR\n");
    }
}

// Execute a pipeline of two commands, with optional redirection for the right command.
void execute_pipeline(
    char **left_arguments,
    char **right_arguments,
    char *redirect_path,
    bool append
)
{
    int descriptors[2];
    int left_pid;
    int right_pid;
    int left_wait;
    int right_wait;
    // Create a pipe for inter-process communication between the two commands.
    // pipe object is created in kernel, and we only support a single pipe between two commands.
    if (sys_pipe(descriptors) < 0) {
        printf("PIPE ERR\n");
        return;
    }

    // Fork the left command process.
    left_pid = fork();
    if (left_pid < 0) {
        // If fork fails, close the pipe descriptors for cleanup.
        close(descriptors[0]);
        close(descriptors[1]);
        printf("FORK ERR\n");
        return;
    }
    // In the left command process (child process), redirect stdout to the write end of the pipe.    
    if (left_pid == 0) {
        // Close the read end of the pipe, as it's not needed in the left command process.
        close(descriptors[0]);
        // Redirect stdout (fd 1) to the write end of the pipe (descriptors[1]).
        if (dup2(descriptors[1], 1) < 0) {
            close(descriptors[1]);
            printf("PIPE DUP ERR\n");
            exit(1);
        }
        //close the write end of the pipe, as it's now duplicated to stdout and not needed anymore.
        close(descriptors[1]);
        // Execute the left command with its arguments.
        execve(left_arguments[0], left_arguments, 0);
        printf("EXECVE ERR\n");
        exit(1);
    }

    // Fork the right command process.
    right_pid = fork();
    if (right_pid < 0) {
        close(descriptors[0]);
        close(descriptors[1]);
        printf("FORK ERR\n");
        if (waitpid(left_pid, 0) < 0) {
            printf("PIPE LEFT WAIT ERR\n");
        }
        return;
    }
    // In the right command process (child process), redirect stdin (fd 0) to the read end of the pipe.
    if (right_pid == 0) {
        close(descriptors[1]);
        if (dup2(descriptors[0], 0) < 0) {
            close(descriptors[0]);
            printf("PIPE DUP ERR\n");
            exit(1);
        }
        close(descriptors[0]);
        if (redirect_path != 0) {
            if (redirect_stdout(redirect_path, append) < 0) {
                printf("REDIRECT ERR\n");
                exit(1);
            }
        }
        // Execute the right command with its arguments.
        execve(right_arguments[0], right_arguments, 0);
        printf("EXECVE ERR\n");
        exit(1);
    }
    // In the parent process (the shell), close both ends of the pipe, as they are not needed.
    close(descriptors[0]);
    close(descriptors[1]);
    // Wait for both child processes to finish and check for errors.
    left_wait = waitpid(left_pid, 0);
    right_wait = waitpid(right_pid, 0);
    if (left_wait < 0) {
        printf("PIPE LEFT WAIT ERR\n");
    }
    if (right_wait < 0) {
        printf("PIPE RIGHT WAIT ERR\n");
    }
}

int parse_kill_pid(char *text)
{
    int position;
    int value;
    int digit;

    position = 0;
    value = 0;
    if (text[0] == 0) {
        return -1;
    }

    while (text[position] != 0) {
        if (text[position] < '0') {
            return -1;
        }
        if (text[position] > '9') {
            return -1;
        }
        digit = text[position] - '0';
        if (value > 214748364) {
            return -1;
        }
        if (value == 214748364) {
            if (digit > 7) {
                return -1;
            }
        }
        value = value * 10 + digit;
        position = position + 1;
    }

    if (value == 0) {
        return -1;
    }
    return value;
}

int run_kill_command(char **arguments)
{
    int process_id;

    if (arguments[1] == 0) {
        return -1;
    }
    if (arguments[2] == 0) {
        return -1;
    }
    if (arguments[3] != 0) {
        return -1;
    }
    if (strcmp(arguments[1], "-9") != 0) {
        return -1;
    }

    process_id = parse_kill_pid(arguments[2]);
    if (process_id < 0) {
        return -1;
    }
    return kill(process_id, 9);
}

int main(void)
{
    char input[128];
    char *arguments[9];
    char *left_arguments[9];
    char *right_arguments[9];
    char *redirect_path;
    int bytes_read;
    int pipeline_status;
    int redirect_status;
    bool append;
    int kill_result;
    bool running;

    running = true;

    // Main loop for the shell
    while (running) {
        printf("$ \r");
        // Read input from the user
        bytes_read = read(0, input, 127);
        if (bytes_read <= 0) {
            running = false;
        } else {
            // Null-terminate the input 
            input[bytes_read] = 0;
            // Normalize the input to handle backspaces and carriage returns
            normalize_input(input, bytes_read);
            // If the input is not empty, parse and execute the command
            if (input[0] != 0) {
                // Parse the input for redirection and pipeline syntax
                // like "command > file" 
                redirect_status = parse_redirection(
                    input,
                    &redirect_path,
                    &append
                );
                if (redirect_status < 0) {
                    printf("shell2: invalid redirection syntax\n");
                } else {
                    // Parse the input for pipeline syntax 
                    // like "command1 | command2"
                    pipeline_status = parse_pipeline(
                        input,
                        left_arguments,
                        right_arguments
                    );
                    if (pipeline_status < 0) {
                        printf("shell2: unsupported command syntax\n");
                    } else if (pipeline_status == 1) {
                        // If a pipeline is detected, execute the commands 
                        // in the pipeline
                        // left_arguments: like "command1 arg1 arg2"
                        // right_arguments contains the command and arguments for the 
                        // right side of the pipeline
                        // redirect_path: if there is a redirection, this is the path to the file
                        // append: if the redirection is an append operation
                        execute_pipeline(
                            left_arguments,
                            right_arguments,
                            redirect_path,
                            append
                        );
                    } else {
                        // If no pipeline is detected, parse the usualcommand and execute it
                        parse_command(input, arguments);
                        if (arguments[0] != 0) {
                            if (redirect_path == 0) {
                                if (is_quit(input)) {
                                    running = false;
                                } else if (strcmp(arguments[0], "kill") == 0) {
                                    // If the command is "kill", run the kill command 
                                    //with the provided arguments '-9'
                                    kill_result = run_kill_command(arguments);
                                    if (kill_result < 0) {
                                        printf(
                                            "kill: usage: kill -9 PID or no such process\n"
                                        );
                                    }
                                } else {
                                    execute_command(
                                        arguments,
                                        redirect_path,
                                        append
                                    );
                                }
                            } else {
                                execute_command(
                                    arguments,
                                    redirect_path,
                                    append
                                );
                            }
                        } else if (redirect_status > 0) {
                            printf("shell2: missing command\n");
                        }
                    }
                }
            }
        }
    }

    return 0;
}
