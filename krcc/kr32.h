// Function declarations for the KR32 userland routines.
int puts(char *string);
int putchar(int character);
int strlen(char *string);
int strcmp(const char *left, const char *right);
int write(int descriptor, char *buffer, int length);
int read(int descriptor, char *buffer, int length);
int open(char *path, int flags);
int close(int descriptor);
int mkdir(char *path);
int rmdir(char *path);
int unlink(char *path);
int fork(void);
int execve(char *path, char **arguments, char **environment);
int waitpid(int process_id, int *status);
int sleep(int milliseconds);
void exit(int status);
char *malloc(int size);
void free(char *pointer);
