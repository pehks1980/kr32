#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(void)
{
    int descriptors[2];
    int process_id;
    int count;
    int wait_result;
    const char *message = "quit";
    //char message[4];
    char received[5];

    if (sys_pipe(descriptors) < 0) {
        printf("pipe creation failed\n");
        return 1;
    }

    process_id = fork();
    if (process_id < 0) {
        close(descriptors[0]);
        close(descriptors[1]);
        printf("fork failed\n");
        return 1;
    }

    if (process_id == 0) {
        close(descriptors[1]);
        count = read(descriptors[0], received, 4);
        close(descriptors[0]);
        if (count != 4) {
            printf("process 2: pipe read failed\n");
            return 1;
        }

        received[4] = 0;
        printf("process 2 received: %s\n", received);
        return 0;
    }

    close(descriptors[0]);
    //message[0] = 'f';
    //message[1] = 'u';
    //message[2] = 'c';
    //message[3] = 'k';
    //message[4] = 0;
    printf("process 1 copying: %s\n", message);
    count = write(descriptors[1], message, 4);
    close(descriptors[1]);
    wait_result = waitpid(process_id, 0);

    if (count != 4) {
        printf("process 1: pipe write failed\n");
        return 1;
    }
    if (wait_result < 0) {
        printf("process 1: wait failed\n");
        return 1;
    }

    return 0;
}
