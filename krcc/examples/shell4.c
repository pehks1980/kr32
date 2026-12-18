#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdlib.h>
#include "stdbool.h"

int resolve_path(char *input, char *output, char *current_directory)
{
    char combined[256];
    int read_position;
    int write_position;
    int component_start;
    int component_length;
    int output_position;
    int i;

    write_position = 0;
    if (input[0] != '/') {
        i = 0;
        while (current_directory[i] != 0 && write_position < 254) {
            combined[write_position] = current_directory[i];
            write_position = write_position + 1;
            i = i + 1;
        }
        if (write_position > 1) {
            if (combined[write_position - 1] != '/') {
                combined[write_position] = '/';
                write_position = write_position + 1;
            }
        }
    }
    i = 0;
    while (input[i] != 0 && write_position < 254) {
        combined[write_position] = input[i];
        write_position = write_position + 1;
        i = i + 1;
    }
    if (input[i] != 0) {
        return -1;
    }
    combined[write_position] = 0;

    output[0] = '/';
    output_position = 1;
    output[1] = 0;
    read_position = 1;
    while (combined[read_position] != 0) {
        while (combined[read_position] == '/') {
            read_position = read_position + 1;
        }
        if (combined[read_position] != 0) {
            component_start = read_position;
            while (
                combined[read_position] != 0
                && combined[read_position] != '/'
            ) {
                read_position = read_position + 1;
            }
            component_length = read_position - component_start;
            if (
                component_length == 1
                && combined[component_start] == '.'
            ) {
                i = i;
            } else if (
                component_length == 2
                && combined[component_start] == '.'
                && combined[component_start + 1] == '.'
            ) {
                while (output_position > 1 && output[output_position - 1] != '/') {
                    output_position = output_position - 1;
                }
                if (output_position > 1) {
                    output_position = output_position - 1;
                }
                output[output_position] = 0;
            } else {
                if (output_position > 1) {
                    output[output_position] = '/';
                    output_position = output_position + 1;
                }
                if (output_position + component_length >= 128) {
                    return -1;
                }
                i = 0;
                while (i < component_length) {
                    output[output_position] = combined[component_start + i];
                    output_position = output_position + 1;
                    i = i + 1;
                }
                output[output_position] = 0;
            }
        }
    }
    return 0;
}

int is_shell_builtin(char *name)
{
    if (strcmp(name, "cd") == 0) return 1;
    if (strcmp(name, "echo") == 0) return 1;
    if (strcmp(name, "help") == 0) return 1;
    if (strcmp(name, "type") == 0) return 1;
    if (strcmp(name, "quit") == 0) return 1;
    if (strcmp(name, "kill") == 0) return 1;
    return 0;
}

int command_is_file_utility(char *name)
{
    int start;
    int i;

    start = 0;
    i = 0;
    while (name[i] != 0) {
        if (name[i] == '/') start = i + 1;
        i = i + 1;
    }
    if (strcmp(&name[start], "cat") == 0) return 1;
    if (strcmp(&name[start], "ls") == 0) return 1;
    if (strcmp(&name[start], "cp") == 0) return 1;
    if (strcmp(&name[start], "rm") == 0) return 1;
    if (strcmp(&name[start], "mkdir") == 0) return 1;
    if (strcmp(&name[start], "rmdir") == 0) return 1;
    return 0;
}

void prepare_external_arguments(
    char **arguments,
    char *current_directory,
    char **allocated_paths
)
{
    char *command_name;
    char *path;
    int i;
    int has_slash;
    int start;

    command_name = arguments[0];
    has_slash = 0;
    i = 0;
    while (command_name[i] != 0) {
        if (command_name[i] == '/') has_slash = 1;
        i = i + 1;
    }
    path = malloc(128);
    if (path == 0) return;
    allocated_paths[0] = path;
    if (has_slash) {
        if (resolve_path(command_name, path, current_directory) == 0) {
            arguments[0] = path;
        }
    } else {
        path[0] = '/'; path[1] = 'b'; path[2] = 'i'; path[3] = 'n';
        path[4] = '/';
        i = 0;
        while (command_name[i] != 0 && i < 122) {
            path[i + 5] = command_name[i];
            i = i + 1;
        }
        path[i + 5] = 0;
        arguments[0] = path;
    }

    if (!command_is_file_utility(command_name)) return;
    start = 0;
    i = 0;
    while (command_name[i] != 0) {
        if (command_name[i] == '/') start = i + 1;
        i = i + 1;
    }
    if (
        strcmp(&command_name[start], "ls") == 0
        && arguments[1] == 0
    ) {
        path = malloc(128);
        if (path != 0) {
            strcpy(path, current_directory);
            arguments[1] = path;
            arguments[2] = 0;
            allocated_paths[1] = path;
        }
        return;
    }
    i = 1;
    while (arguments[i] != 0) {
        if (arguments[i][0] != '-' && arguments[i][0] != '/') {
            path = malloc(128);
            if (path != 0 && resolve_path(arguments[i], path, current_directory) == 0) {
                arguments[i] = path;
                allocated_paths[i] = path;
            } else if (path != 0) {
                free(path);
            }
        }
        i = i + 1;
    }
}

int run_type_command(char **arguments, char *current_directory)
{
    char path[128];
    int i;
    int descriptor;
    int slash;
    int j;

    if (arguments[1] == 0) {
        printf("type: usage: type NAME...\n");
        return 0;
    }
    i = 1;
    while (arguments[i] != 0) {
        if (is_shell_builtin(arguments[i])) {
            printf("%s is a shell builtin\n", arguments[i]);
        } else {
            slash = 0;
            j = 0;
            while (arguments[i][j] != 0) {
                if (arguments[i][j] == '/') slash = 1;
                j = j + 1;
            }
            if (slash) {
                if (resolve_path(arguments[i], path, current_directory) < 0) {
                    printf("type: path too long\n");
                } else {
                    descriptor = open(path, O_DIRECTORY);
                    if (descriptor >= 0) {
                        close(descriptor);
                        printf("%s is a directory\n", arguments[i]);
                    } else {
                        descriptor = open(path, O_RDONLY);
                        if (descriptor >= 0) {
                            close(descriptor);
                            printf("%s is %s\n", arguments[i], path);
                        } else {
                            printf("%s: not found\n", arguments[i]);
                        }
                    }
                }
            } else {
                path[0] = '/'; path[1] = 'b'; path[2] = 'i'; path[3] = 'n';
                path[4] = '/';
                if (strlen(arguments[i]) > 122) {
                    printf("type: command name too long\n");
                } else {
                    strcpy(&path[5], arguments[i]);
                    descriptor = open(path, O_DIRECTORY);
                    if (descriptor >= 0) {
                        close(descriptor);
                        printf("%s is a directory\n", arguments[i]);
                    } else {
                        descriptor = open(path, O_RDONLY);
                        if (descriptor >= 0) {
                            close(descriptor);
                            printf("%s is %s\n", arguments[i], path);
                        } else {
                            printf("%s: not found\n", arguments[i]);
                        }
                    }
                }
            }
        }
        i = i + 1;
    }
    return 0;
}

int run_builtin(char **arguments, char *current_directory)
{
    char path[128];
    int descriptor;
    int i;

    if (strcmp(arguments[0], "echo") == 0) {
        i = 1;
        while (arguments[i] != 0) {
            if (i > 1) puts(" ");
            puts(arguments[i]);
            i = i + 1;
        }
        puts("\n");
        return 0;
    }
    if (strcmp(arguments[0], "help") == 0) {
        puts("Builtins: cd echo help type kill quit\n");
        puts("External programs are loaded from /bin.\n");
        return 0;
    }
    if (strcmp(arguments[0], "type") == 0) {
        return run_type_command(arguments, current_directory);
    }
    if (strcmp(arguments[0], "cd") == 0) {
        if (arguments[1] == 0) {
            strcpy(path, "/");
        } else if (arguments[2] != 0) {
            printf("cd: usage: cd [DIRECTORY]\n");
            return 0;
        } else {
            if (resolve_path(arguments[1], path, current_directory) < 0) {
                printf("cd: path too long\n");
                return 0;
            }
        }
        descriptor = open(path, O_DIRECTORY);
        if (descriptor < 0) {
            if (arguments[1] == 0) {
                printf("cd: cannot open /\n");
            } else {
                printf("cd: not a directory: %s\n", arguments[1]);
            }
            return 0;
        }
        close(descriptor);
        strcpy(current_directory, path);
        return 0;
    }
    return -1;
}

// Check if the given command is "quit", indicating that the shell should exit.
bool is_quit(char *command)
{
    const char *str = "quit";
    if (strcmp(str, command) == 0) {
        return true;
    }
    return false;
}

// Normalize the input buffer by removing backspace and delete characters, 
// and ignoring newline and carriage return characters.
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

// Decode escape sequences in a string, converting them to their corresponding characters.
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

// Start a new argument in the command line parsing process, storing its position in the arguments array.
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

// Parse a string representing a process ID for the kill command, ensuring it is a valid integer.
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

// Parse a string representing a process ID for the kill command, ensuring it is a valid integer.
int scan_command_separator(
    char *line,
    int *separator_position,
    bool *background
)
{
    int read_position;
    int quote;
    int value;

    read_position = 0;
    quote = 0;
    *separator_position = -1;
    *background = false;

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
        } else if (value == ';') {
            *separator_position = read_position;
            return 1;
        } else if (value == '&') {
            if (line[read_position + 1] == '&') {
                return -1;
            }
            *separator_position = read_position;
            *background = true;
            return 2;
        } else {
            read_position = read_position + 1;
        }
    }

    if (quote != 0) {
        return -1;
    }
    return 0;
}

// Parse a string representing a process ID for the kill command, ensuring it is a valid integer.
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

// Parse a string representing a process ID for the kill command, ensuring it is a valid integer.
int parse_redirection(
    char *line,
    char **redirect_path,
    bool *append
)
{
    // operator_position is the index of the redirection operator ('>' or '>>') in the command line.
    int operator_position;
    int result;
    int operator_length;
    // command_position is the index of the first non-space character after the redirection operator.
    int command_position;
    char *target_arguments[9];

    *redirect_path = 0;
    *append = false;

    // Scan the command line for redirection operators ('>' or '>>') 
    // and determine their position and type.
    result = scan_redirection(line, &operator_position, append);
    if (result < 0) {
        return -1;
    }
    if (result == 0) {
        return 0;
    }

    operator_length = 1;
    // If the redirection operator is '>>', set the operator length to 2.
    if (*append) {
        operator_length = 2;
    }
    // Null-terminate the command line at the position of the redirection operator.
    line[operator_position] = 0;
    // Find the first non-space character after the redirection operator to locate the target file path.
    command_position = 0;
    while (line[command_position] == ' ') {
        command_position = command_position + 1;
    }
    if (line[command_position] == 0) {
        return -1;
    }
    // Parse the command line after the redirection operator to extract the target file path.
    // target_arguments will hold the parsed arguments after the redirection operator. ie file path
    parse_command(&line[operator_position + operator_length], target_arguments);
    if (target_arguments[0] == 0) {
        return -1;
    }
    if (target_arguments[1] != 0) {
        return -1;
    }
    // Set the redirect_path to the first argument after 
    // the redirection operator, which is the target file path.   
    *redirect_path = target_arguments[0];
    return 1;
}

// Parse a pipeline command line into left and right commands, ensuring there is only one pipe.
int parse_pipeline(
    char *line,
    char **left_arguments,
    char **right_arguments
)
{
    int pipe_position;
    int result;
    // Scan the command line for a pipe operator ('|') and determine its position.
    result = scan_pipeline(line, &pipe_position);
    if (result != 1) {
        return result;
    }

    line[pipe_position] = 0;
    // Parse the left command (before the pipe) into arguments.
    parse_command(line, left_arguments);
    // Parse the right command (after the pipe) into arguments.
    parse_command(&line[pipe_position + 1], right_arguments);
    if (left_arguments[0] == 0) {
        return -1;
    }
    if (right_arguments[0] == 0) {
        return -1;
    }

    return 1;
}

// Redirect the standard output of the current process to a file.
int redirect_stdout(char *path, bool append)
{
    int flags;
    int descriptor;

    flags = 0x15; /* O_WRONLY | O_CREATE | O_TRUNC */
    // If append is true, (>>) set the flags to open the file 
    // in append mode instead of truncating it.
    if (append) {
        flags = 0x19; /* O_WRONLY | O_CREATE | O_APPEND */
    }
    // Open the file at the specified path with the determined flags.
    descriptor = open(path, flags);
    if (descriptor < 0) {
        return -1;
    }
    // Duplicate the file descriptor to standard output (fd 1), 
    // so that subsequent writes to stdout will go to the file.
    if (dup2(descriptor, 1) < 0) {
        close(descriptor);
        return -1;
    }
    // Close the original file descriptor, as it is no longer needed after duplication.
    if (close(descriptor) < 0) {
        return -1;
    }
    return 0;
}

// Track the process ID of a background command, storing it in the 
// provided array and incrementing the count.
void track_background_pid(int process_id, int *pids, int *count)
{
    if (*count >= 16) {
        printf("shell4: background process table full\n");
        return;
    }
    pids[*count] = process_id;
    *count = *count + 1;
}

// Print the process ID of a background command that has been started.
void print_background_pid(char *command, int process_id)
{
    printf("%s is pid %d\n", command, process_id);
}

// Reap background processes that have exited, removing their PIDs from the tracking array.
void reap_background(int *pids, int *count)
{
    int active_pids[16];
    int active_count;
    int process_index;
    int active_index;
    int found;

    // Get the list of currently active process IDs from the kernel.
    // system call getprocs fills the active_pids array with the IDs 
    // of currently running processes, up to a maximum of 16.
    active_count = getprocs(active_pids, 16);
    if (active_count < 0) {
        printf("shell4: getprocs error\n");
        return;
    }
    // Iterate through the tracked background process IDs and check if they are still active.
    process_index = 0;
    while (process_index < *count) {
        found = 0;
        active_index = 0;
        while (active_index < active_count) {
            if (active_pids[active_index] == pids[process_index]) {
                found = 1;
            }
            active_index = active_index + 1;
        }
        // If the process ID is still active, keep it in the tracking array; otherwise, remove it.
        if (found) {
            process_index = process_index + 1;
        } else {
            /* The scheduler destroys exited tasks before getprocs sees them. */
            active_index = process_index;
            while (active_index + 1 < *count) {
                pids[active_index] = pids[active_index + 1];
                active_index = active_index + 1;
            }
            *count = *count - 1;
        }
    }
}

// Execute a command, with optional redirection and background execution.
int execute_command(
    char **arguments,
    char *redirect_path,
    bool append,
    bool background
)
{
    int child_pid;

    child_pid = fork();
    if (child_pid < 0) {
        printf("FORK ERR\n");
        return -1;
    } else if (child_pid == 0) {
        // In the child process, handle redirection if specified.
        if (redirect_path != 0) {
            // Redirect stdout to the specified file, handling append mode if requested.
            if (redirect_stdout(redirect_path, append) < 0) {
                printf("REDIRECT ERR\n");
                exit(1);
            }
        }
        // Execute the command with its arguments, after handling any redirection.
        execve(arguments[0], arguments, 0);
        printf("EXECVE ERR\n");
        exit(1);
    }
    // In the parent process, if the command is to be run in the background, 
    // return the child PID; otherwise, wait for the child to finish.
    if (background) {
        return child_pid;
    } else if (waitpid(child_pid, 0) < 0) {
        printf("COMMAND WAIT ERR\n");
        return -1;
    }
    return 0;
}

// Execute a pipeline of two commands, with optional redirection for the right command.
void execute_pipeline(
    char **left_arguments,
    char **right_arguments,
    char *redirect_path,
    int *options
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
            if (redirect_stdout(redirect_path, options[0] != 0) < 0) {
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
    if (options[1] != 0) {
        options[2] = left_pid;
        options[3] = right_pid;
    } else {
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
}

// Parse a string representing a process ID for the kill command, ensuring it is a valid integer.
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

// Run the kill command with the given arguments, which should be in the form of "kill -9 PID".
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

// Execute a command line, handling redirection, pipelines, and background execution.
int execute_command_line(
    char *line,
    bool background,
    int *background_state,
    char *current_directory
)
{
    char *arguments[9];
    char *left_arguments[9];
    char *right_arguments[9];
    char *left_allocated_paths[9];
    char *right_allocated_paths[9];
    char *allocated_paths[9];
    char *redirect_path;
    int pipeline_options[4];
    int child_pid;
    int pipeline_status;
    int redirect_status;
    bool append;
    int kill_result;
    int builtin_status;
    int allocation_index;
    char *resolved_redirect;

    allocation_index = 0;
    resolved_redirect = 0;
    while (allocation_index < 9) {
        left_allocated_paths[allocation_index] = 0;
        right_allocated_paths[allocation_index] = 0;
        allocated_paths[allocation_index] = 0;
        allocation_index = allocation_index + 1;
    }

    redirect_status = parse_redirection(line, &redirect_path, &append);
    if (redirect_status < 0) {
        printf("shell4: invalid redirection syntax\n");
        return 0;
    }

    pipeline_status = parse_pipeline(
        line,
        left_arguments,
        right_arguments
    );
    if (pipeline_status < 0) {
        printf("shell4: unsupported command syntax\n");
        return 0;
    }
    if (pipeline_status == 1) {
        prepare_external_arguments(
            left_arguments,
            current_directory,
            left_allocated_paths
        );
        prepare_external_arguments(
            right_arguments,
            current_directory,
            right_allocated_paths
        );
        if (redirect_path != 0) {
            resolved_redirect = malloc(128);
            if (
                resolved_redirect == 0
                || resolve_path(redirect_path, resolved_redirect, current_directory) < 0
            ) {
                printf("shell4: redirect path too long\n");
                return 0;
            }
            redirect_path = resolved_redirect;
        }
        pipeline_options[0] = append;
        pipeline_options[1] = background;
        pipeline_options[2] = 0;
        pipeline_options[3] = 0;
        // Execute the pipeline of commands, handling redirection and background execution as specified.
        execute_pipeline(
            left_arguments,
            right_arguments,
            redirect_path,
            pipeline_options
        );
        // If the command is to be run in the background, 
        // track the PIDs of the left and right commands.
        if (background) {
            // If the left command is running in the background, track its PID and print it.
            if (pipeline_options[2] > 0) {
                track_background_pid(
                    pipeline_options[2],
                    &background_state[1],
                    &background_state[0]
                );
                print_background_pid(
                    left_arguments[0],
                    pipeline_options[2]
                );
            }
            // If the right command is running in the background, track its PID and print it.
            if (pipeline_options[3] > 0) {
                track_background_pid(
                    pipeline_options[3],
                    &background_state[1],
                    &background_state[0]
                );
                print_background_pid(
                    right_arguments[0],
                    pipeline_options[3]
                );
            }
        }
        allocation_index = 0;
        while (allocation_index < 9) {
            if (left_allocated_paths[allocation_index] != 0) {
                free(left_allocated_paths[allocation_index]);
            }
            if (right_allocated_paths[allocation_index] != 0) {
                free(right_allocated_paths[allocation_index]);
            }
            allocation_index = allocation_index + 1;
        }
        if (resolved_redirect != 0 && redirect_status > 0) {
            free(resolved_redirect);
        }
        return 0;
    }

    parse_command(line, arguments);
    if (arguments[0] == 0) {
        if (redirect_status > 0) {
            printf("shell4: missing command\n");
        }
        return 0;
    }

    if (redirect_path == 0 && is_quit(line)) {
        if (background) {
            printf("shell4: quit cannot run in background\n");
            return 0;
        }
        return 1;
    }
    if (redirect_path == 0 && strcmp(arguments[0], "kill") == 0) {
        kill_result = run_kill_command(arguments);
        if (kill_result < 0) {
            printf("kill: usage: kill -9 PID or no such process\n");
        }
        return 0;
    }

    if (
        strcmp(arguments[0], "cd") == 0
        && (background || redirect_path != 0)
    ) {
        printf("cd: cannot run in background or with redirection\n");
        return 0;
    }

    if (redirect_path == 0 && !background) {
        builtin_status = run_builtin(arguments, current_directory);
        if (builtin_status >= 0) {
            return 0;
        }
    }

    prepare_external_arguments(
        arguments,
        current_directory,
        allocated_paths
    );
    if (redirect_path != 0) {
        resolved_redirect = malloc(128);
        if (
            resolved_redirect == 0
            || resolve_path(redirect_path, resolved_redirect, current_directory) < 0
        ) {
            printf("shell4: redirect path too long\n");
            return 0;
        }
        redirect_path = resolved_redirect;
    }

    child_pid = execute_command(
        arguments,
        redirect_path,
        append,
        background
    );
    allocation_index = 0;
    while (allocation_index < 9) {
        if (allocated_paths[allocation_index] != 0) {
            free(allocated_paths[allocation_index]);
        }
        allocation_index = allocation_index + 1;
    }
    if (resolved_redirect != 0 && redirect_status > 0) {
        free(resolved_redirect);
    }
    if (background && child_pid > 0) {
        track_background_pid(
            child_pid,
            &background_state[1],
            &background_state[0]
        );
        print_background_pid(arguments[0], child_pid);
    }
    return 0;
}

int main(void)
{
    // read buffer for user input, 128 bytes max
    char input[128];
    int bytes_read;
    // command_position is the index in the input buffer where the current command starts
    int command_position;
    // separator_position is the index in the input buffer where the command separator (';' or '&') 
    // is found
    int separator_position;
    // separator_status indicates the type of command separator found: 0 = none, 1 = ';', 2 = '&'
    int separator_status;
    // segment_status indicates the result of executing a command 
    // segment: 0 = success, 1 = quit, -1 = error
    int segment_status;
    // Slot 0 stores the count; slots 1 through 16 store process IDs.
    int background_state[17];
    // background indicates whether the current command should run in the background
    bool background;
    bool running;
    // processing_commands indicates whether there are more commands to process in the input line
    bool processing_commands;
    char current_directory[128];

    running = true;
    background_state[0] = 0;
    strcpy(current_directory, "/");

    // Main loop for the shell
    while (running) {
        reap_background(&background_state[1], &background_state[0]);
        printf("$ \r");
        // Read input from the user
        bytes_read = read(0, input, 127);
        if (bytes_read <= 0) {
            running = false;
        } else {
            // Null-terminate the input 
            input[bytes_read] = 0;
            // Normalize backspaces and remove line terminators before parsing.
            normalize_input(input, bytes_read);
            // If the input is not empty, parse and execute the command
            if (input[0] != 0) {
                command_position = 0;
                // Process multiple commands separated by ';' or '&' in the input line
                processing_commands = true;
                while (
                    running
                    && processing_commands
                    && input[command_position] != 0
                ) {
                    // Reap any background processes that have completed before 
                    // processing the next command 
                    reap_background(&background_state[1], &background_state[0]);
                    // Scan for command separators (';' or '&') in the input line
                    separator_status = scan_command_separator(
                        &input[command_position],
                        &separator_position,
                        &background
                    );
                    if (separator_status < 0) {
                        printf("shell4: invalid command separator\n");
                        processing_commands = false;
                    } else {
                        // if a command separator is found, temporarily null-terminate 
                        // the command at that position
                        // so that the command can be executed independently 
                        // of the rest of the input line
                        if (separator_status > 0) {
                            input[command_position + separator_position] = 0;
                        }
                        // Execute the command segment, which may be a single command 
                        // or a pipeline of commands
                        segment_status = execute_command_line(
                            &input[command_position],
                            background,
                            background_state,
                            current_directory
                        );
                        // If the command segment indicates that the shell should quit,
                        // set running to false to exit the main loop
                        if (segment_status > 0) {
                            running = false;
                        }
                        // If a command separator was found, move the command position
                        // to the next command segment in the input line for further processing
                        // command segment is terminated by either ';' or '&', 
                        // so we need to skip over the separator
                        if (separator_status == 0) {
                            processing_commands = false;
                        } else {
                            // Move the command position to the next command segment after the separator
                            command_position = command_position + separator_position + 1;
                        }
                    }
                }
            }
        }
    }

    return 0;
}
