int opendir(char *path);
int readdir(int directory, char *entry_buffer);
int closedir(int directory);
void rewinddir(int directory);
int dirfd(int directory);
int is_dir(char *path);
int list_directory(char *path);
