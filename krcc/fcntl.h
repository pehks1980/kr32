int open(char *path, int flags);

#define O_RDONLY 0x00
#define O_WRONLY 0x10
#define O_RDWR 0x20
#define O_CREATE 0x01
#define O_EXCL 0x02
#define O_TRUNC 0x04
#define O_APPEND 0x08
#define O_DIRECTORY 0x100
